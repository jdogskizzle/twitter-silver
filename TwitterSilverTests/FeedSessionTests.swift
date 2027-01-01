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
