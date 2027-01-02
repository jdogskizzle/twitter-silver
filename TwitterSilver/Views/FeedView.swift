import SilverCore
import SwiftUI

struct FeedView<Header: View>: View {
    @ObservedObject var session: FeedSession
    /// The tweet a thread was opened for, shown larger than the rest.
    var focus: String?
    /// That tweet, if it's known before the thread has loaded.
    var known: FeedItem?
    /// Scrolls to the top when this changes.
    var topSignal = 0
    /// Told how far this is scrolled from its top.
    var onScroll: (CGFloat) -> Void = { _ in }
    @ViewBuilder var header: Header
    @State private var showsBrowser = false
    @ObservedObject private var filter = RegionFilter.shared

    var body: some View {
        ScrollViewReader { scroll in
            content
                .onChange(of: topSignal) { _ in withAnimation { scroll.scrollTo("top", anchor: .top) } }
                .onChange(of: session.feed.items.isEmpty) { isEmpty in
                    // Tweets this one replies to arrive above it, and shouldn't push it away.
                    guard !isEmpty, let focus,
                          let index = session.feed.items.firstIndex(where: { $0.entries.contains { $0.tweet?.id == focus } }),
                          index > 0 else { return }
                    let id = session.feed.items[index].id
                    DispatchQueue.main.async { scroll.scrollTo(id, anchor: .top) }
                }
        }
        .environment(\.feedSession, session)
        .task(id: [session.generation, session.feed.items.count, filter.blocked.count]) {
            guard !filter.blocked.isEmpty, session.source.isFiltered else { return }
            await CountryBook.shared.lookUp(session.feed.items.flatMap(\.entries).compactMap(\.tweet).flatMap(\.voices))
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 0).id("top")
                header
                if #unavailable(iOS 16) {
                    // Pulling to refresh only works on lists there.
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await session.load() } }
                        .font(.footnote)
                        .padding(.bottom, 8)
                }
                if session.phase == .loaded || known != nil { rows }
                switch session.phase {
                case .idle, .loading:
                    ProgressView().controlSize(.large).padding(.top, known == nil ? 80 : 32)
                case .failed(let message):
                    problem("Something went wrong", message)
                case .needsLogin:
                    problem("Twitter wants you to log in again", "Open the browser view to continue.")
                case .loaded:
                    EmptyView()
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .onScrollOfContent(onScroll)
        }
        .onScroll(onScroll)
        .refreshable { await session.load() }
        .task { await session.start() }
        .sheet(isPresented: $showsBrowser, onDismiss: { Task { await session.load() } }) {
            BrowserView(
                title: "Twitter",
                url: session.phase == .needsLogin ? Site.login : session.source.url,
                closesAfterLogin: false)
        }
    }

    private var items: [FeedItem] {
        if session.feed.items.isEmpty, session.phase != .loaded, let known { return [known] }
        return session.feed.items
    }

    @ViewBuilder private var rows: some View {
        if let problem = session.refreshProblem {
            VStack(spacing: 2) {
                Text("Couldn’t refresh").bold()
                Text(problem).foregroundStyle(.secondary)
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
            .padding(10)
            Divider()
        }
        if items.isEmpty, session.feed.hidRead {
            // Still looking further down for something new, until there's no more.
            if session.moreFailed || !session.feed.hasMore {
                Notice(title: "You’re all caught up", message: "Twitter has no new Tweets for you right now.") {
                    Bird(size: 56)
                } actions: {
                    Button("Show Tweets you’ve seen") { Task { await session.load(showingRead: true) } }
                }
            }
        } else if items.isEmpty {
            if session.profile?.isProtected == true {
                Notice(title: "These Tweets are protected") { Image(systemName: "lock") }
            } else {
                Notice(title: session.source.holdsTweets ? "No Tweets here yet" : "Nothing here yet") { Bird(size: 56) }
            }
        }
        ForEach(filter.apply(to: items, of: session.source, keeping: focus)) { item in
            FeedItemView(
                item: item, focus: focus,
                waits: filter.waits && !filter.blocked.isEmpty && session.source.isFiltered)
                .marksRead(item)
            Divider()
        }
        if let focus, session.phase == .loaded, !session.feed.hasMore, session.feed.items.last?.entries.last?.tweet?.id == focus {
            Text("No replies yet").foregroundStyle(.secondary).padding(.vertical, 32)
        }
        if session.feed.hasMore, session.phase == .loaded {
            Group {
                if session.moreFailed {
                    Button("Couldn’t load more. Try again") { Task { await session.loadMore() } }
                } else {
                    ProgressView()
                        // Restarts after a refresh, and when a page has arrived and the end is still in view.
                        .task(id: [session.generation, session.feed.items.count, session.isLoadingMore ? 1 : 0]) { await session.loadMore() }
                }
            }
            .padding(.vertical, 24)
        }
    }

    private func problem(_ title: String, _ message: String) -> some View {
        Notice(title: title, message: message) {
            Image(systemName: "exclamationmark.bubble")
        } actions: {
            Button("Try again") { Task { await session.load() } }.buttonStyle(.borderedProminent)
            Button("Open browser view") { showsBrowser = true }
        }
    }
}

private struct FeedItemView: View {
    let item: FeedItem
    let focus: String?
    let waits: Bool

    var body: some View {
        VStack(spacing: 0) {
            if item.isPinned {
                TweetNote(text: "Pinned Tweet", symbol: "pin.fill")
            }
            ForEach(Array(item.entries.enumerated()), id: \.element.id) { index, entry in
                switch entry {
                case .tweet(let tweet):
                    if tweet.id == focus {
                        FocusedTweetView(tweet: tweet)
                    } else {
                        let row = TweetRow(tweet: tweet, continues: index < item.entries.count - 1)
                        if waits { CoveredTweet(tweet: tweet) { row } } else { row }
                    }
                case .unavailable(_, let message):
                    UnavailableTweet(message: message).padding()
                case .user(let user): UserRow(user: user)
                case .trend(let trend): TrendRow(trend: trend)
                case .list(let list): ListRow(list: list)
                case .activity(let activity): ActivityRow(activity: activity)
                }
            }
        }
    }
}

/// Holds a tweet back until it's known where its author is based.
private struct CoveredTweet<Content: View>: View {
    let tweet: Tweet
    @ViewBuilder var content: Content
    @State private var isShown = false
    @State private var gaveUp = false

    var body: some View {
        if isShown || tweet.voices.allSatisfy({ CountryBook.shared.knows($0) }) {
            content
        } else {
            HStack {
                Text(gaveUp ? "Couldn’t check where this is from" : "Checking where this is from…").foregroundStyle(.secondary)
                Spacer()
                Button("Show") { isShown = true }
            }
            .font(.footnote)
            .padding(14)
            .task {
                for handle in tweet.voices { _ = await CountryBook.shared.country(of: handle) }
                if Task.isCancelled { return }
                if tweet.voices.allSatisfy({ CountryBook.shared.knows($0) }) { isShown = true } else { gaveUp = true }
            }
        }
    }
}

/// A feed that fills a screen of its own.
struct FeedScreen: View {
    let title: String
    @StateObject private var session: FeedSession

    init(_ source: FeedSource, title: String) {
        self.title = title
        _session = StateObject(wrappedValue: FeedSession(source))
    }

    var body: some View {
        FeedView(session: session) { EmptyView() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

private extension FeedSource {
    var holdsTweets: Bool {
        switch self {
        case .explore, .activity, .lists, .followers, .following, .retweeters, .likers, .search(_, .people): false
        default: true
        }
    }
}
