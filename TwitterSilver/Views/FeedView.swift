import SilverCore
import SwiftUI

struct FeedView<Header: View>: View {
    @ObservedObject var session: FeedSession
    /// The tweet a thread was opened for, shown larger than the rest.
    var focus: String?
    @ViewBuilder var header: Header
    @State private var showsBrowser = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                header
                if #unavailable(iOS 16) {
                    // Pulling to refresh only works on lists there.
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await session.load() } }
                        .font(.footnote)
                        .padding(.bottom, 8)
                }
                switch session.phase {
                case .idle, .loading:
                    ProgressView().controlSize(.large).padding(.top, 80)
                case .failed(let message):
                    problem("Something went wrong", message)
                case .needsLogin:
                    problem("Twitter wants you to log in again", "Open the browser view to continue.")
                case .loaded:
                    rows
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await session.load() }
        .task { await session.start() }
        .sheet(isPresented: $showsBrowser, onDismiss: { Task { await session.load() } }) {
            BrowserView(
                title: "Twitter",
                url: session.phase == .needsLogin ? Site.login : session.source.url,
                closesAfterLogin: false)
        }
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
        if session.feed.items.isEmpty {
            if session.profile?.isProtected == true {
                Notice(title: "These Tweets are protected") { Image(systemName: "lock") }
            } else {
                Notice(title: session.source.holdsTweets ? "No Tweets here yet" : "Nothing here yet") { Bird(size: 56) }
            }
        }
        ForEach(session.feed.items) { item in
            FeedItemView(item: item, focus: focus)
            Divider()
        }
        if session.feed.hasMore {
            Group {
                if session.moreFailed {
                    Button("Couldn’t load more. Try again") { Task { await session.loadMore() } }
                } else {
                    ProgressView()
                        // Restarts after a refresh, and when a page arrives and the end is still in view.
                        .task(id: [session.generation, session.feed.items.count]) { await session.loadMore() }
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
                        TweetRow(tweet: tweet, continues: index < item.entries.count - 1)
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
