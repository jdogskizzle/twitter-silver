import Combine
import Foundation
import SilverCore

/// Loads one feed through a borrowed browser page.
@MainActor
final class FeedSession: ObservableObject, HiddenPageOwner {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
        case needsLogin
    }

    let source: FeedSource
    @Published private(set) var feed = Feed()
    @Published private(set) var profile: User?
    @Published private(set) var phase = Phase.idle
    @Published private(set) var isLoadingMore = false
    /// Set when the site didn't answer a request for more.
    @Published private(set) var moreFailed = false
    /// Why a refresh failed, while the tweets from before it stay on screen.
    @Published private(set) var refreshProblem: String?

    private var page: HiddenPage?
    private var replaceNext = true
    /// Increases with each load, so that answers to an earlier one are ignored.
    @Published private(set) var generation = 0
    private var answers = 0
    /// For going over tweets again that were read before.
    private var showsRead = false
    private var setbacks = 0
    /// When the site asked for something of this feed that hasn't been answered.
    private var askedAt: Date?
    private var lastProblem: String?
    private let patience: TimeInterval
    private let refreshPatience: TimeInterval

    init(_ source: FeedSource, patience: TimeInterval = 25, refreshPatience: TimeInterval = 10) {
        self.source = source
        self.patience = patience
        self.refreshPatience = refreshPatience
    }

    deinit {
        guard let page else { return }
        Task { @MainActor in HiddenPagePool.shared.giveBack(page) }
    }

    func start() async {
        guard phase == .idle else { return }
        await load()
    }

    /// Returns once the feed has loaded or failed. Tweets already on screen stay there until then.
    func load(showingRead: Bool = false) async {
        showsRead = showingRead
        #if DEBUG
        if Demo.isOn { return showDemo() }
        #endif
        generation += 1
        let current = generation
        let isRefresh = !feed.items.isEmpty
        replaceNext = true
        moreFailed = false
        isLoadingMore = false
        refreshProblem = nil
        lastProblem = nil
        askedAt = nil
        phase = isRefresh ? .loaded : .loading

        if await open(in: current, within: isRefresh ? refreshPatience : patience) { return }
        // The page may be stuck. One more try with a new one, unless Twitter has said no.
        if isRefresh, current == generation, lastProblem == nil, phase != .needsLogin {
            if let page { HiddenPagePool.shared.discard(page) }
            page = nil
            if await open(in: current, within: refreshPatience) { return }
        }

        guard current == generation, phase != .needsLogin else { return }
        // Until the next load, an answer can only be a late one to this refresh.
        if isRefresh {
            refreshProblem = lastProblem ?? "Twitter didn’t respond."
        } else if profile != nil, lastProblem == nil {
            phase = .loaded  // Protected or empty accounts have no timeline to fetch.
        } else {
            phase = .failed(lastProblem ?? "Twitter didn’t respond.")
        }
    }

    /// Opens the feed's address and waits for its first tweets.
    private func open(in current: Int, within limit: TimeInterval) async -> Bool {
        let isNewPage = page == nil
        guard let page = await readyPage(), current == generation else { return false }
        let before = answers
        if isNewPage, page.isWarm {
            await page.navigate(to: source.url)
            // The site may already have this in its own memory and fetch nothing. Then reload.
            if await answered(after: before, in: current, within: 6) { return true }
            guard current == generation, page === self.page, lastProblem == nil else { return false }
        }
        page.load(source.url)
        if case .home(let tab) = source {
            Task { await page.selectTab(tab.rawValue) }
        }
        return await answered(after: before, in: current, within: limit)
    }

    func loadMore() async {
        guard phase == .loaded, feed.hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreFailed = false
        let current = generation
        let before = answers
        // Whether the site is known to be showing this feed, so that its silence means something.
        var isSettled = page != nil

        if page == nil {
            // The page was taken while this screen was in the background: open it again.
            guard let page = await readyPage(), current == generation else { return }
            page.load(source.url)
            if case .home(let tab) = source { Task { await page.selectTab(tab.rawValue) } }
            _ = await answered(after: before, in: current, within: patience)
        }
        // A page that was open all along has no old tweets to get past.
        let wasOpen = isSettled
        isSettled = isSettled || answers != before

        // A reopened page starts from the top, so several pages may hold nothing new.
        let count = feed.items.count
        var repeats = 0
        for _ in 0..<12 {
            guard current == generation, feed.items.count == count, feed.hasMore, let page else { break }
            HiddenPagePool.shared.touch(page)
            let seen = answers
            await page.scrollToEnd()
            var outcome = await nextPage(after: seen, in: current, within: source.isThread ? 3 : 5)
            if outcome == .notAsked, current == generation {
                if feed.waitsForPress { await page.pressForMore() } else { await page.scrollToEnd() }
                outcome = await nextPage(after: seen, in: current, within: source.isThread ? 3 : 8)
            }
            guard current == generation else { return }
            if source.isThread, isSettled {
                // Threads say there may be more even at their end. If the site itself sees no need to ask, that's all.
                if outcome == .answered, wasOpen, feed.items.count == count { repeats += 1 }
                if outcome == .notAsked || repeats == 2 { feed.end() }
            }
            guard outcome == .answered else { break }
        }
        guard current == generation else { return }
        isLoadingMore = false
        moreFailed = feed.hasMore && feed.items.count == count
    }

    private enum Outcome { case answered, notAsked, failed }

    /// Waits for the next page, and longer once the site has asked for it.
    private func nextPage(after count: Int, in current: Int, within limit: TimeInterval) async -> Outcome {
        let deadline = Date() + limit
        let before = setbacks
        while answers == count {
            guard current == generation, page != nil, setbacks == before else { return .failed }
            if let askedAt {
                if Date() > askedAt + 20 {
                    self.askedAt = nil
                    return .failed
                }
            } else if Date() > deadline {
                return .notAsked
            }
            await Task.detached { try? await Task.sleep(nanoseconds: 50_000_000) }.value
        }
        return .answered
    }

    private func readyPage() async -> HiddenPage? {
        if let page { return page }
        let borrowed = await HiddenPagePool.shared.borrow(for: self)
        if let page {
            HiddenPagePool.shared.giveBack(borrowed)
            return page
        }
        page = borrowed
        return borrowed
    }

    /// Waits until the timeline has been answered, or the load has failed or been replaced.
    private func answered(after count: Int, in current: Int, within limit: TimeInterval) async -> Bool {
        let deadline = Date() + limit
        let before = setbacks
        while answers == count {
            guard current == generation, page != nil, Date() < deadline, setbacks == before else { return false }
            // Not cancelled with the view's task: a load that has started should finish.
            await Task.detached { try? await Task.sleep(nanoseconds: 50_000_000) }.value
        }
        return true
    }

    // MARK: HiddenPageOwner

    func page(_ page: HiddenPage, asked request: CapturedResponse) {
        if page === self.page, source.accepts(request) { askedAt = Date() }
    }

    func page(_ page: HiddenPage, received response: CapturedResponse) {
        if response.isEmbedded { receiveEmbedded(page, response) }
        let isProfile = source.acceptsProfile(response)
        guard page === self.page, isProfile || source.accepts(response),
              source.matches(response, userID: profile?.id) else { return }
        if !isProfile { askedAt = nil }
        // A later page that was asked for before the refresh. It mustn't replace the feed.
        if replaceNext, !isProfile, FeedSource.isContinuation(response) { return }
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
            // Pages hold other data besides the feed, which is no failure.
            let isOptional = response.isEmbedded || response.operation == "ExplorePage"
            switch result {
            case .success(.profile(let user)):
                profile = user
            case .success(.timeline(let timeline)):
                SeenTweets.shared.remember(timeline.items)
                let read = showsRead ? [] : ReadTweets.shared.hidden(in: source)
                if replaceNext { feed.replace(with: timeline, hiding: read) } else { feed.append(timeline, hiding: read) }
                if case .thread(let id) = source, let last = feed.items.last?.entries.last?.tweet, last.id == id, last.replies == 0 {
                    feed.end()
                }
                replaceNext = false
                refreshProblem = nil
                phase = .loaded
                answers += 1
            case .failure where isOptional:
                break
            case .failure(.message(let message)):
                fail(message)
            case .failure(.unreadable):
                fail("Twitter sent something this app doesn’t understand. It may need an update.")
            }
        }
    }

    /// In the site's new design an account comes written into its page.
    private func receiveEmbedded(_ page: HiddenPage, _ response: CapturedResponse) {
        guard page === self.page, case .profile(let handle, _) = source, source.accepts(response) else { return }
        let current = generation
        Task {
            let user = await Task.detached { try? ResponseParser.profile(response.body) }.value
            guard current == generation, let user, user.handle.lowercased() == handle.lowercased() else { return }
            profile = user
        }
    }

    private enum Parsed: Sendable {
        case profile(User)
        case timeline(TimelinePage)
    }

    func page(_ page: HiddenPage, failedWith message: String) {
        guard page === self.page else { return }
        fail(message)
    }

    func pageNeedsLogin(_ page: HiddenPage) {
        guard page === self.page else { return }
        phase = .needsLogin
        setbacks += 1
    }

    func pageWasTaken(_ page: HiddenPage) {
        guard page === self.page else { return }
        self.page = nil
        HiddenPagePool.shared.giveBack(page)
        if replaceNext { lastProblem = "The page was closed to free up memory." }
        setbacks += 1
    }

    /// Ends whatever is waiting. That then decides what to show.
    private func fail(_ message: String) {
        lastProblem = message
        setbacks += 1
    }

    #if DEBUG
    private func showDemo() {
        if Demo.isSlow, case .thread = source {
            phase = .loading
            return
        }
        feed.replace(with: Demo.timeline(for: source))
        SeenTweets.shared.remember(feed.items)
        if case .profile = source { profile = Demo.profile }
        phase = .loaded
    }
    #endif
}
