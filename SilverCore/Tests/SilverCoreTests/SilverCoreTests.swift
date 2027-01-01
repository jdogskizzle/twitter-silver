import Foundation
import SilverFixtures
import Testing
@testable import SilverCore

private func home() throws -> [FeedItem] { try ResponseParser.timeline(Fixtures.home).items }
private func tweet(_ items: [FeedItem], _ index: Int) throws -> Tweet { try #require(items[index].entries.first?.tweet) }

@Suite struct ParsingTests {
    @Test func homeDropsAdsAndUnknownEntries() throws {
        let page = try ResponseParser.timeline(Fixtures.home)
        #expect(page.items.count == 7)
        #expect(page.adsRemoved == 1)
        #expect(page.hasMore)
        #expect(!page.items.flatMap(\.entries).contains { $0.tweet?.plainText.contains("BUY") == true })
    }

    @Test func textRuns() throws {
        let tweet = try tweet(home(), 0)
        #expect(tweet.text == [
            .text("Morning! Tea & twigs with "), .mention("harbourheron"), .text(" <3 "), .tag("#birdsong"), .text(" "),
            .link(display: "twitter.com/harbourheron/s…", url: URL(string: "https://x.com/harbourheron/status/2005000000000000002")!),
        ])
        #expect(tweet.author.badge == .blue)
        #expect(tweet.views == 48213)
        #expect(tweet.url.absoluteString == "https://twitter.com/wren_example/status/2005000000000000001")
    }

    @Test func quoteHidesItsLinkAndKeepsMedia() throws {
        let tweet = try tweet(home(), 1)
        #expect(tweet.plainText == "This view never gets old")
        guard case .tweet(let quoted)? = tweet.quote else { Issue.record("no quote"); return }
        #expect(quoted.plainText == "High tide at the harbour.")
        #expect(quoted.media.first?.altText == "Waves against a harbour wall")
        #expect(quoted.author.badge == .government)
    }

    @Test func retweetShowsFullOriginal() throws {
        let tweet = try tweet(home(), 2)
        #expect(tweet.retweetedBy?.handle == "harbourheron")
        #expect(tweet.author.handle == "wren_example")
        #expect(tweet.plainText.hasSuffix("usual number of characters."))
    }

    @Test func conversationDropsLeadingMention() throws {
        let entries = try home()[3].entries
        #expect(entries.count == 2)
        #expect(entries[1].tweet?.plainText == "Save me a cup")
        #expect(entries[1].tweet?.replyingTo == "wren_example")
    }

    @Test func pollVideoAndCard() throws {
        let items = try home()
        #expect(try tweet(items, 4).poll?.totalVotes == 1000)
        #expect(try tweet(items, 4).card == nil)
        #expect(try tweet(items, 5).media.first?.kind == .video(URL(string: "https://video.twimg.com/high.mp4")!))
        #expect(try tweet(items, 5).media.first?.duration == 42.5)
        #expect(try tweet(items, 6).card?.url.absoluteString == "https://example.com/feeders")
    }

    @Test func threadKeepsTombstonesInBirdLanguage() throws {
        let page = try ResponseParser.timeline(Fixtures.thread)
        #expect(page.items.count == 3)
        #expect(page.adsRemoved == 1)
        #expect(page.items[2].entries == [.unavailable(id: "tweet-5", message: "This Tweet was deleted by the Tweet author.")])
        #expect(!page.hasMore)
    }

    @Test func profile() throws {
        let user = try ResponseParser.profile(Fixtures.profile)
        #expect(user.joined == "March 2006")
        #expect(user.bio == [.text("Small bird, loud voice. Tea & twigs.")])
        #expect(user.location == "The nest")
        #expect(user.website?.display == "example.com")
        #expect(try ResponseParser.timeline(Fixtures.userTweets).items.first?.isPinned == true)
    }

    @Test func badResponses() {
        #expect(throws: ResponseError.unreadable) { try ResponseParser.timeline("<html>") }
        #expect(throws: ResponseError.unreadable) { try ResponseParser.timeline("{}") }
        #expect(throws: ResponseError.message("Nope")) { try ResponseParser.timeline(#"{"errors":[{"message":"Nope"}]}"#) }
        #expect(throws: ResponseError.message("Account suspended")) {
            try ResponseParser.profile(#"{"data":{"user":{"result":{"__typename":"UserUnavailable","reason":"Suspended"}}}}"#)
        }
        #expect(throws: ResponseError.message("This account doesn’t exist")) { try ResponseParser.profile(#"{"data":{}}"#) }
    }

    @Test func dateFromID() {
        #expect(TweetParser.date(fromID: "20") == nil)
        let date = TweetParser.date(fromID: "1050118621198921728")
        #expect(abs((date?.timeIntervalSince1970 ?? 0) - 1_539_202_764) < 1)
    }
}

@Suite struct FeedTests {
    @Test func deduplicatesAndEnds() throws {
        var feed = Feed()
        let page = try ResponseParser.timeline(Fixtures.home)
        #expect(feed.append(page) == 7)
        #expect(feed.append(page) == 0)
        #expect(feed.hasMore)
        try feed.append(ResponseParser.timeline(Fixtures.end))
        #expect(!feed.hasMore)
        #expect(Set(feed.items.map(\.id)).count == feed.items.count)
        feed.replace(with: page)
        #expect(feed.items.count == 7)
    }
}

@Suite struct RoutingTests {
    @Test func sourceURLs() {
        #expect(FeedSource.search("c++ & #birds", .latest).url.absoluteString
            == "https://x.com/search?q=c%2B%2B%20%26%20%23birds&src=typed_query&f=live")
        #expect(FeedSource.profile(handle: "wren", .replies).url.absoluteString == "https://x.com/wren/with_replies")
    }

    @Test func acceptsOnlyItsOwnResponses() {
        let get = CapturedResponse(
            operation: "TweetDetail", url: "https://x.com/i/api/graphql/abc/TweetDetail?variables=%7B%22focalTweetId%22%3A%2242%22%7D",
            status: 200, body: "")
        #expect(FeedSource.thread(id: "42").accepts(get))
        #expect(!FeedSource.thread(id: "43").accepts(get))
        let post = CapturedResponse(
            operation: "SearchTimeline", url: "https://x.com/i/api/graphql/abc/SearchTimeline", status: 200,
            requestBody: #"{"variables":{"rawQuery":"tea"}}"#, body: "")
        #expect(FeedSource.search("tea", .top).accepts(post))
        #expect(!FeedSource.search("twigs", .top).accepts(post))
    }

    @Test func destinations() {
        func go(_ text: String) -> Destination? { Destination(URL(string: text)!) }
        #expect(go("https://x.com/wren/status/42?s=20") == .thread(id: "42"))
        #expect(go("https://twitter.com/i/web/status/42") == .thread(id: "42"))
        #expect(go("https://twitter.com/wren") == .profile(handle: "wren"))
        #expect(go("https://x.com/hashtag/tea") == .search("#tea"))
        #expect(go("https://x.com/settings") == nil)
        #expect(go("https://example.com/wren") == nil)
        #expect(go(TextRun.tag("#tea").linkURL!.absoluteString) == .search("#tea"))
    }

    @Test func counts() {
        #expect([7, 999, 1_000, 1_250, 15_900, 999_999, 3_400_000].map(Format.count)
            == ["7", "999", "1K", "1.2K", "15K", "999K", "3.4M"])
        #expect([42.5, 725, 3_723].map(Format.duration) == ["0:43", "12:05", "1:02:03"])
    }

    @Test func handles() {
        #expect(["wren_1", "", "sixteen_letters_", "naïve", "a b"].map(Destination.isHandle) == [true, false, false, false, false])
    }
}
