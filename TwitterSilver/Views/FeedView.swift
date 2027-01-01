import SilverCore
import SwiftUI

struct FeedView<Header: View>: View {
    let session: FeedSession
    /// The tweet a thread was opened for, shown larger than the rest.
    var focus: String?
    @ViewBuilder var header: Header
    @State private var showsBrowser = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                header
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
        if session.feed.items.isEmpty {
            ContentUnavailableView(
                session.profile?.isProtected == true ? "These Tweets are protected" : "No Tweets here yet",
                systemImage: session.profile?.isProtected == true ? "lock" : "bird")
                .padding(.top, 40)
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
                        // The count restarts this when a page arrives and the end is still in view.
                        .task(id: session.feed.items.count) { await session.loadMore() }
                }
            }
            .padding(.vertical, 24)
        } else if session.moreFailed {
            Text("Couldn’t refresh").font(.footnote).foregroundStyle(.secondary).padding()
        }
    }

    private func problem(_ title: String, _ message: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.bubble")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") { Task { await retry() } }.buttonStyle(.borderedProminent)
            Button("Open browser view") { showsBrowser = true }
        }
        .padding(.top, 40)
    }

    private func retry() async { await session.load() }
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
                }
            }
        }
    }
}
