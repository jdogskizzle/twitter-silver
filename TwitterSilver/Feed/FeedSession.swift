import Observation
import SilverCore

/// Loads one feed through a borrowed browser page.
@MainActor @Observable
final class FeedSession: WebPageOwner {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
        case needsLogin
    }

    let source: FeedSource
    private(set) var feed = Feed()
    private(set) var profile: User?
    private(set) var phase = Phase.idle
    private(set) var isLoadingMore = false
    /// Set when the site didn't answer a request for more.
    private(set) var moreFailed = false

    @ObservationIgnored private var page: WebPage?
    @ObservationIgnored private var replaceNext = true
    /// Increases with each load, so that answers to an earlier one are ignored.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var answers = 0
    private let patience: Duration

    init(_ source: FeedSource, patience: Duration = .seconds(25)) {
        self.source = source
        self.patience = patience
    }

    isolated deinit {
        if let page { WebPagePool.shared.giveBack(page) }
    }

    func start() async {
        guard phase == .idle else { return }
        await load()
    }

    /// Returns once the feed has loaded or failed.
    func load() async {
        #if DEBUG
        if Demo.isOn { return showDemo() }
        #endif
        generation += 1
        let current = generation
        replaceNext = true
        moreFailed = false
        isLoadingMore = false
        phase = feed.items.isEmpty ? .loading : .loaded

        let isNewPage = page == nil
        guard let page = await readyPage(), current == generation else { return }
        let before = answers
        if isNewPage, page.isWarm {
            await page.navigate(to: source.url)
            // The site may already have this in its own memory and fetch nothing. Then reload.
            if await !answered(after: before, in: current, within: .seconds(6)) {
                guard current == generation else { return }
                page.load(source.url)
            }
        } else {
            page.load(source.url)
        }
        if case .home(let tab) = source {
            Task { await page.selectTab(tab.rawValue) }
        }

        if await !answered(after: before, in: current, within: patience), current == generation {
            if profile != nil {
                phase = .loaded  // Protected or empty accounts have no timeline to fetch.
            } else if phase != .needsLogin {
                phase = .failed("Twitter didn’t respond.")
            }
        }
    }

    func loadMore() async {
        guard phase == .loaded, feed.hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreFailed = false
        let current = generation
        let before = answers

        if page == nil {
            // The page was taken while this screen was in the background: open it again.
            guard let page = await readyPage(), current == generation else { return }
            page.load(source.url)
            if case .home(let tab) = source { Task { await page.selectTab(tab.rawValue) } }
            _ = await answered(after: before, in: current, within: patience)
        }

        // A reopened page starts from the top, so several pages may hold nothing new.
        let count = feed.items.count
        for _ in 0..<12 {
            guard current == generation, feed.items.count == count, feed.hasMore, let page else { break }
            WebPagePool.shared.touch(page)
            let seen = answers
            await page.scrollToEnd()
            if await !answered(after: seen, in: current, within: .seconds(5)) {
                await page.scrollToEnd()
                guard await answered(after: seen, in: current, within: .seconds(8)) else { break }
            }
        }
        guard current == generation else { return }
        isLoadingMore = false
        moreFailed = feed.hasMore && feed.items.count == count
    }

    private func readyPage() async -> WebPage? {
        if let page { return page }
        let borrowed = await WebPagePool.shared.borrow(for: self)
        if let page {
            WebPagePool.shared.giveBack(borrowed)
            return page
        }
        page = borrowed
        return borrowed
    }

    /// Waits until the timeline has been answered, or the load has failed or been replaced.
    private func answered(after count: Int, in current: Int, within limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while answers == count {
            guard current == generation, page != nil, ContinuousClock.now < deadline else { return false }
            if case .failed = phase { return false }
            if phase == .needsLogin { return false }
            // Not cancelled with the view's task: a load that has started should finish.
            await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
        }
        return true
    }

    // MARK: WebPageOwner

    func page(_ page: WebPage, received response: CapturedResponse) {
        let isProfile = source.acceptsProfile(response)
        guard page === self.page, isProfile || source.accepts(response),
              source.matches(response, userID: profile?.id) else { return }
        let current = generation

        switch response.status {
        case 200: break
        case 401, 403: return fail("Twitter refused the request. Try opening it in the browser view.")
        case 429: return fail("You’ve reached Twitter’s limit for now. Try again in a few minutes.")
        default: return fail("Twitter had a problem (\(response.status)).")
        }

        Task {
            // Parsing a page of tweets is slow enough to drop frames.
            let result = await Task.detached { () -> Result<Parsed, ResponseError> in
                do throws(ResponseError) {
                    return .success(isProfile
                        ? .profile(try ResponseParser.profile(response.body))
                        : .timeline(try ResponseParser.timeline(response.body)))
                } catch {
                    return .failure(error)
                }
            }.value
            guard current == generation else { return }
            switch result {
            case .success(.profile(let user)):
                profile = user
            case .success(.timeline(let timeline)):
                if replaceNext { feed.replace(with: timeline) } else { feed.append(timeline) }
                replaceNext = false
                phase = .loaded
                answers += 1
            case .failure(.message(let message)):
                fail(message)
            case .failure(.unreadable):
                fail("Twitter sent something this app doesn’t understand. It may need an update.")
            }
        }
    }

    private enum Parsed: Sendable {
        case profile(User)
        case timeline(TimelinePage)
    }

    func page(_ page: WebPage, failedWith message: String) {
        guard page === self.page else { return }
        fail(message)
    }

    func pageNeedsLogin(_ page: WebPage) {
        guard page === self.page else { return }
        phase = .needsLogin
    }

    func pageWasTaken(_ page: WebPage) {
        guard page === self.page else { return }
        self.page = nil
        WebPagePool.shared.giveBack(page)
        if phase == .loading { fail("The page was closed to free up memory.") }
    }

    /// Keeps tweets that are already on screen.
    private func fail(_ message: String) {
        if feed.items.isEmpty { phase = .failed(message) } else { moreFailed = true }
    }

    #if DEBUG
    private func showDemo() {
        feed.replace(with: Demo.timeline(for: source))
        if case .profile = source { profile = Demo.profile }
        phase = .loaded
    }
    #endif
}
