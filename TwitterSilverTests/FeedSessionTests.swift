import Foundation
import SilverCore
import SilverFixtures
import Testing
@testable import TwitterSilver

extension AppTests {
/// Loads feeds from a stand-in for the site, which answers each visit as the test says.
@MainActor
@Suite(.serialized) struct FeedSessionTests {
    /// Waits long by default, as browser pages can take many seconds to start on a busy test machine.
    private func session(refreshPatience: TimeInterval = 20) -> FeedSession {
        HiddenPagePool.shared.removeAll()
        return FeedSession(.home(.forYou), patience: 40, refreshPatience: refreshPatience)
    }

    /// A page that answers once, and again with the end of the feed when scrolled.
    private func page(_ status: Int, _ body: String) -> String {
        """
        <meta name="viewport" content="width=device-width"><div style="height: 5000px"></div>
        <script>
        const answer = (status, body, cursor) => webkit.messageHandlers.silver.postMessage({
          kind: "response", operation: "HomeTimeline", status, body,
          url: "https://x.com/i/api/graphql/a/HomeTimeline?variables=" + encodeURIComponent(JSON.stringify(cursor ? { cursor } : {})),
        });
        answer(\(status), \(quoted(body)));
        addEventListener("scroll", () => answer(200, \(quoted(Fixtures.end)), "next"), { once: true });
        </script>
        """
    }

    private func quoted(_ text: String) -> String {
        String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
    }

    @Test func refreshesAndThenLoadsMore() async throws {
        defer { HiddenPage.stub = nil }
        HiddenPage.stub = { _ in page(200, Fixtures.home) }
        let session = session()
        await session.start()
        #expect(session.phase == .loaded && session.feed.items.count == 7 && session.feed.hasMore)
        let generation = session.generation
        await session.load()
        #expect(session.phase == .loaded && session.refreshProblem == nil && session.feed.items.count == 7)
        // The bottom of the feed waits on this, as the number of tweets may not have changed.
        #expect(session.generation != generation)
        await session.loadMore()
        #expect(!session.isLoadingMore)
    }

    @Test func refreshLeavesOutReadTweets() async throws {
        defer {
            HiddenPage.stub = nil
            ReadTweets.shared.forget(Account.shared.currentID)
        }
        HiddenPage.stub = { _ in page(200, Fixtures.home) }
        let session = session()
        await session.start()
        try #require(session.phase == .loaded && session.feed.items.count == 7)
        let read = try #require(session.feed.items.first?.entries.first?.tweet)
        ReadTweets.shared.mark([read])
        // Nothing goes from under the reader's eyes until they refresh.
        #expect(session.feed.items.count == 7)
        await session.load()
        #expect(session.feed.items.count == 6 && session.feed.hidRead)
        await session.load(showingRead: true)
        #expect(session.feed.items.count == 7)
    }

    @Test func refusedRefreshEndsAtOnceAndKeepsTweets() async throws {
        defer { HiddenPage.stub = nil }
        HiddenPage.stub = { _ in page(200, Fixtures.home) }
        let session = session()
        await session.start()
        try #require(session.phase == .loaded)
        HiddenPage.stub = { _ in page(429, "") }
        let start = Date()
        await session.load()
        // Well before it would have given up waiting.
        #expect(Date().timeIntervalSince(start) < 15)
        #expect(session.phase == .loaded && session.feed.items.count == 7)
        #expect(session.refreshProblem?.contains("limit") == true)
    }

    /// A thread that answers once, and then does as `more` says each time it's scrolled.
    private func thread(_ id: String, _ body: String, more: String = "") -> String {
        """
        <meta name="viewport" content="width=device-width"><div style="height: 5000px"></div>
        <script>
        const body = \(quoted(body));
        const url = (cursor) => "https://x.com/i/api/graphql/a/TweetDetail?variables="
          + encodeURIComponent(JSON.stringify({ focalTweetId: "\(id)", ...(cursor ? { cursor } : {}) }));
        const post = (kind, body, cursor) => webkit.messageHandlers.silver.postMessage({
          kind, operation: "TweetDetail", status: 200, body, url: url(cursor),
        });
        post("response", body);
        let scrolls = 0;
        addEventListener("scroll", () => { scrolls++; \(more) });
        </script>
        """
    }

    private func open(_ id: String, _ html: String) async throws -> FeedSession {
        HiddenPagePool.shared.removeAll()
        HiddenPage.stub = { _ in html }
        let session = FeedSession(.thread(id: id), patience: 40)
        await session.start()
        try #require(session.phase == .loaded)
        return session
    }

    @Test func tweetWithoutRepliesIsAllThereIs() async throws {
        defer { HiddenPage.stub = nil }
        let id = "2005000000000000010"
        let session = try await open(id, thread(id, Fixtures.quietThread))
        #expect(session.feed.items.count == 1 && !session.feed.hasMore)
    }

    @Test func threadEndsWhenTheSiteAsksForNoMore() async throws {
        defer { HiddenPage.stub = nil }
        let id = "2005000000000000001"
        let session = try await open(id, thread(id, Fixtures.openThread))
        try #require(session.feed.hasMore)
        await session.loadMore()
        #expect(!session.feed.hasMore && !session.moreFailed && !session.isLoadingMore && session.feed.items.count == 2)
    }

    @Test func threadEndsWhenTheSameRepliesComeAgain() async throws {
        defer { HiddenPage.stub = nil }
        let id = "2005000000000000001"
        let session = try await open(id, thread(id, Fixtures.openThread, more: #"post("response", body, "more")"#))
        await session.loadMore()
        #expect(!session.feed.hasMore && !session.moreFailed && session.feed.items.count == 2)
    }

    @Test func slowRepliesAreWaitedFor() async throws {
        defer { HiddenPage.stub = nil }
        let id = "2005000000000000001"
        let more = #"if (scrolls === 1) { post("request", "", "more"); setTimeout(() => post("response", body.replaceAll("2005000000000000007", "2005000000000000077"), "more"), 8000) }"#
        let session = try await open(id, thread(id, Fixtures.openThread, more: more))
        await session.loadMore()
        #expect(session.feed.items.count == 3 && session.feed.hasMore && !session.moreFailed)
    }

    @Test func silentRefreshTriesANewPageAndThenGivesUp() async throws {
        defer { HiddenPage.stub = nil }
        HiddenPage.stub = { _ in page(200, Fixtures.home) }
        let session = session(refreshPatience: 3)
        await session.start()
        try #require(session.phase == .loaded)
        var visits = 0
        HiddenPage.stub = { _ in visits += 1; return "<p>Nothing" }
        await session.load()
        #expect(visits == 2)
        #expect(session.phase == .loaded && session.feed.items.count == 7 && session.refreshProblem != nil)
    }
}
}
