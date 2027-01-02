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
    @Test func leavesOutReadTweets() throws {
        let page = try ResponseParser.timeline(Fixtures.home)
        let first = try #require(page.items.first?.entries.first?.tweet?.id)
        var feed = Feed()
        feed.replace(with: page, hiding: [first])
        // The conversation it's also part of has a reply that wasn't read, so that stays whole.
        #expect(feed.items.first?.entries.first?.tweet?.id != first && feed.hidRead)
        #expect(feed.items.contains { $0.entries.count == 2 && $0.entries[0].tweet?.id == first })
        // A page of nothing but read tweets isn't the end.
        feed.replace(with: page, hiding: Set(page.items.flatMap(\.entries).compactMap { $0.tweet?.id }))
        #expect(feed.items.isEmpty && feed.hasMore && feed.hidRead)
        feed.replace(with: page)
        #expect(!feed.hidRead && feed.items.count == 7)
    }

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

@Suite struct FeatureTests {
    @Test func viewerStateNoteAndSource() throws {
        let tweet = try tweet(home(), 0)
        #expect(tweet.isLiked && !tweet.isRetweeted && !tweet.isBookmarked)
        #expect(tweet.source == "Twitter for iPhone")
        #expect(tweet.note == [
            .text("Wrens prefer coffee. "), .link(display: "example.com/wrens", url: URL(string: "https://example.com/wrens")!),
        ])
    }

    @Test func activity() throws {
        let page = try ResponseParser.timeline(Fixtures.activity)
        #expect(page.items.count == 4 && page.hasMore)
        guard case .activity(let first)? = page.items[0].entries.first,
              case .activity(let third)? = page.items[2].entries.first else { Issue.record("wrong kind"); return }
        #expect(first.message == "Harbour Heron and Finch & Co liked your Tweet")
        #expect(first.kind == .like && first.users.count == 2 && first.tweet != nil && first.date != nil)
        #expect(first.url?.absoluteString == "https://twitter.com/wren_example")
        #expect(third.message == "Finch & Co Retweeted your Tweet")
        #expect(page.items[3].entries.first?.tweet?.plainText == "Save me a cup")
    }

    @Test func namesKeepTheirWords() throws {
        let text = Fixtures.activity.replacingOccurrences(of: "Harbour Heron", with: "Last Post")
        guard case .activity(let item)? = try ResponseParser.timeline(text).items[1].entries.first else { Issue.record("wrong kind"); return }
        #expect(item.message == "Last Post followed you")
    }

    @Test func trendsPeopleAndLists() throws {
        let trends = try ResponseParser.timeline(Fixtures.explore).items
        #expect(trends.count == 3)
        #expect(trends.first?.entries == [.trend(Trend(
            name: "#birdsong", context: "Trending in Nature", detail: "12.4K Tweets", url: FeedSource.search("#birdsong", .top).url))])
        let people = try ResponseParser.timeline(Fixtures.people)
        #expect(people.items.count == 2 && !people.hasMore)
        let lists = try ResponseParser.timeline(Fixtures.lists).items
        guard lists.count == 1, case .list(let list)? = lists[0].entries.first else { Issue.record("lists"); return }
        #expect(list.name == "Songbirds" && list.isPrivate && list.members == 12)
    }

    @Test func outcomes() throws {
        func answer(_ status: Int, _ body: String) -> CapturedResponse {
            CapturedResponse(operation: "CreateTweet", url: "", status: status, body: body)
        }
        #expect(try ResponseParser.outcome(answer(200, #"{"data":{"create_tweet":{"tweet_results":{"result":{"rest_id":"9"}}}}}"#)) == "9")
        #expect(try ResponseParser.outcome(answer(200, #"{"data":{"favorite_tweet":"Done"}}"#)) == nil)
        #expect(throws: ResponseError.message("You can’t send this Tweet")) {
            try ResponseParser.outcome(answer(200, #"{"errors":[{"message":"You can’t send this post"}]}"#))
        }
        #expect(throws: ResponseError.self) { try ResponseParser.outcome(answer(403, "")) }
        #expect(ResponseParser.badges(#"{"ntab_unread_count":3,"dm_unread_count":1}"#)! == (3, 1))
        #expect(ResponseParser.badges("{}") == nil)
    }

    @Test func countries() throws {
        let country = try Country.parse(Fixtures.about("Germany", handle: "Wren"), handle: "wren")
        #expect(country == Country(name: "Germany", isCertain: false))
        #expect(throws: ResponseError.self) { try Country.parse(Fixtures.about("Germany", handle: "finch"), handle: "wren") }
        let flags = ["Germany", "United States", "United Kingdom", "Türkiye", "South Korea", "Hong Kong", "Côte d’Ivoire",
                     "West Asia", "North America", "Europe", "Africa", "Nowhere"]
            .map { Country(name: $0, isCertain: true).flag }
        #expect(flags == ["🇩🇪", "🇺🇸", "🇬🇧", "🇹🇷", "🇰🇷", "🇭🇰", "🇨🇮", "🌏", "🌎", "🌍", "🌍", "🌍"])
    }

    @Test func lengths() {
        #expect(["", "hello", "see https://example.com/a/very/long/path ok", "日本", "👍", "👨‍👩‍👧", "café"].map(TweetLength.of) == [0, 5, 30, 4, 2, 2, 4])
    }

    @Test func moreSourcesAndLinks() {
        func go(_ text: String) -> Destination? { Destination(URL(string: text)!) }
        #expect(go("https://twitter.com/i/bookmarks") == .feed(.bookmarks, title: "Bookmarks"))
        #expect(go("https://x.com/i/lists/77") == .feed(.list(id: "77"), title: "List"))
        #expect(go("https://x.com/wren/followers") == .feed(.followers(handle: "wren"), title: "Followers"))
        #expect(go("https://x.com/wren/status/42/retweets") == .feed(.retweeters(id: "42"), title: "Retweeted by"))
        #expect(go("https://x.com/wren/status/42/photo/1") == .thread(id: "42"))
        #expect(go("https://x.com/i/premium_sign_up") == nil)

        let page = CapturedResponse(operation: CapturedResponse.embedded, url: "https://x.com/wren/status/42", status: 200, body: "")
        #expect(FeedSource.thread(id: "42").accepts(page))
        #expect(!FeedSource.thread(id: "2").accepts(page) && !FeedSource.home(.forYou).accepts(page))
        let mentions = CapturedResponse(
            operation: "NotificationsTimeline", url: "https://x.com/i/api/graphql/a/NotificationsTimeline?variables=%7B%22timeline_type%22%3A%22Mentions%22%7D",
            status: 200, body: "")
        #expect(FeedSource.activity(.mentions).accepts(mentions) && !FeedSource.activity(.all).accepts(mentions))
    }

    /// Accounts as the site has sent them since it dropped `legacy`.
    @Test func accountWithoutLegacy() throws {
        let user = try ResponseParser.profile("""
            {"data":{"user":{"result":{"__typename":"User","rest_id":"101",
            "core":{"name":"Wren","screen_name":"wren","created_at":"Tue Mar 21 20:50:14 +0000 2006"},
            "avatar":{"image_url":"https://pbs.twimg.com/a_normal.jpg"},"banner":{"image_url":"https://pbs.twimg.com/profile_banners/101/5"},
            "profile_bio":{"description":"Loud https://t.co/a","entities":{"description":{"urls":[{"url":"https://t.co/a","expanded_url":"https://example.com/","display_url":"example.com"}]}}},
            "relationship_counts":{"followers":12,"following":3},"tweet_counts":{"tweets":40,"media_tweets":1},
            "relationship_perspectives":{"following":true,"followed_by":true},"website":{"url":"https://example.com/nest"}}}}}
            """)
        #expect(user.bannerURL?.absoluteString == "https://pbs.twimg.com/profile_banners/101/5/1500x500")
        #expect(user.followers == 12 && user.following == 3 && user.tweetCount == 40)
        #expect(user.isFollowed && user.followsYou && user.joined != nil)
        #expect(user.bio.last == .link(display: "example.com", url: URL(string: "https://example.com/")!))
        #expect(user.website == .link(display: "example.com", url: URL(string: "https://example.com/nest")!))
    }

    @Test func profileTabs() {
        func answer(_ operation: String) -> CapturedResponse { CapturedResponse(operation: operation, url: "", status: 200, body: "") }
        #expect(FeedSource.profile(handle: "wren", .tweets).accepts(answer("UserOriginalsTimeline")))
        #expect(FeedSource.profile(handle: "wren", .tweets).accepts(answer("UserTweets")))
        #expect(FeedSource.profile(handle: "wren", .replies).accepts(answer("UserRepliesTimeline")))
        #expect(!FeedSource.profile(handle: "wren", .tweets).accepts(answer("UserRepliesTimeline")))
    }

    @Test func regionsHaveOneIdentity() {
        func id(_ name: String) -> String { Country(name: name, isCertain: true).id }
        #expect(id("India") == "IN" && id("Türkiye") == id("Turkey") && id("South Asia") == "south asia")
        #expect(Country.countries.count > 200 && Country.countries.contains { $0.id == "IN" })
        #expect(Set((Country.countries + Country.regions).map(\.id)).count == Country.countries.count + Country.regions.count)
    }

    @Test func hidingAccounts() throws {
        let items = try ResponseParser.timeline(Fixtures.home).items
        #expect(items.compactMap { $0.without([]) } == items)
        let left = items.compactMap { $0.without(["harbourheron"]) }
        #expect(left.count < items.count && !left.isEmpty)
        #expect(!left.flatMap(\.entries).compactMap(\.tweet).flatMap(\.voices).contains("harbourheron"))
        let focus = try #require(items[0].entries[0].tweet)
        #expect(items[0].without(Set(focus.voices)) == nil)
        #expect(items[0].without(Set(focus.voices), keeping: focus.id)?.entries.first?.tweet == focus)
    }

    @Test func replyLimits() throws {
        let page = try ResponseParser.timeline(Fixtures.quietThread)
        let tweet = try #require(page.items.first?.entries.first?.tweet)
        #expect(tweet.replies == 0 && page.hasMore)
        #expect(tweet.replyLimit == ReplyLimit(excludesViewer: true, reason: "Only accounts @harbourheron mentioned can reply."))
        // Limited, but not for the viewer.
        let open = Fixtures.quietThread
            .replacingOccurrences(of: "\"action\":\"Reply\"", with: "\"action\":\"Embed\"")
            .replacingOccurrences(of: "\"limited_actions\":\"limited_replies\",", with: "")
        #expect(try ResponseParser.timeline(open).items.first?.entries.first?.tweet?.replyLimit?.excludesViewer == false)
        // Refused for a reason that only Twitter's own words explain.
        let other = Fixtures.quietThread.replacingOccurrences(of: "ByInvitation", with: "SomethingNew")
        #expect(try ResponseParser.timeline(other).items.first?.entries.first?.tweet?.replyLimit?.reason == "People can reply to this Tweet if mentioned")
        #expect(try ResponseParser.timeline(Fixtures.home).items.flatMap(\.entries).allSatisfy { $0.tweet?.replyLimit == nil })
    }

    @Test func twittersOwnVideoQueue() {
        let source = FeedSource.videos(id: "42", handle: "wren")
        #expect(source.url.absoluteString == "https://x.com/wren/status/42/mediaviewer?currentTweet=42&currentTweetUser=wren")
        func answer(_ id: String) -> CapturedResponse {
            CapturedResponse(
                operation: "ImmersiveMedia", url: "https://x.com/i/api/graphql/a/ImmersiveMedia?variables=%7B%22pinned_tweet_id%22%3A%22\(id)%22%7D",
                status: 200, body: "")
        }
        #expect(source.accepts(answer("42")) && !source.accepts(answer("7")))
        #expect(!source.accepts(CapturedResponse(operation: CapturedResponse.embedded, url: source.url.absoluteString, status: 200, body: "")))
    }

    @Test func videosFollowOneAnother() throws {
        let items = try ResponseParser.timeline(Fixtures.home).items
        var tweet = try #require(items.flatMap(\.entries).compactMap(\.tweet).first { $0.media.contains { $0.kind != .photo } })
        let first = Clip(tweet: tweet, media: try #require(tweet.media.first { $0.kind != .photo }))
        #expect(Clip.queue(from: first, in: items).first == first)
        tweet.id = "9"
        let second = Clip(tweet: tweet, media: first.media)
        let more = items + [FeedItem(entries: [.tweet(tweet)])]
        #expect(Clip.queue(from: first, in: more) == [first, second])
        #expect(Clip.queue(from: second, in: more) == [second])
        #expect(Clip.queue(from: second, in: items) == [second])
    }
}
