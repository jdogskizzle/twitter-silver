import Foundation
import SilverCore
import SilverFixtures
import Testing
import UIKit
@testable import TwitterSilver

extension AppTests {
@MainActor
@Suite(.serialized) struct FeatureTests {
    private func defaults() -> UserDefaults {
        let name = "test-" + UUID().uuidString
        return UserDefaults(suiteName: name)!
    }

    @Test func accountsAreKeptApart() async throws {
        let defaults = defaults()
        defaults.set("wren", forKey: "handle")
        let account = Account(defaults: defaults)
        #expect(account.handle == "wren" && account.slots.count == 1)
        let (first, store) = (account.currentID, account.store)
        guard Account.canAdd else { return }

        await account.add()
        #expect(account.slots.count == 2 && account.currentID != first && account.handle == nil)
        #expect(account.store !== store && account.state == .loggedOut)
        account.note(handle: "heron")
        // What a new launch of the app would see.
        #expect(Account(defaults: defaults).handle == "heron")
        await account.use(first)
        #expect(account.handle == "wren" && account.store === store)
        await account.use(account.slots[1].id)
        await account.logOut()
        #expect(account.slots.map(\.handle) == ["wren"] && account.currentID == first)
    }

    @Test func blockedRegionsLeaveTheTimeline() throws {
        let items = try ResponseParser.timeline(Fixtures.home).items
        let defaults = defaults()
        let filter = RegionFilter(defaults: defaults)
        filter.learned(Country(name: "India", isCertain: true), of: "harbourheron")
        #expect(filter.apply(to: items, of: .home(.forYou), keeping: nil).count == items.count)
        filter.blocked = ["IN"]
        filter.learned(Country(name: "India", isCertain: true), of: "harbourheron")
        filter.learned(Country(name: "Germany", isCertain: true), of: "finchandco")
        #expect(filter.hidden == ["harbourheron"])
        #expect(filter.apply(to: items, of: .home(.forYou), keeping: nil).count < items.count)
        #expect(filter.apply(to: items, of: .profile(handle: "harbourheron", .tweets), keeping: nil) == items)
        #expect(RegionFilter(defaults: defaults).blocked == ["IN"])
    }

    @Test func oneVideoPlaysAtATime() {
        let stage = VideoStage()
        let (first, second) = (UUID(), UUID())
        #expect(stage.current == nil)
        stage.start(first)
        stage.start(second)
        stage.leave(first)
        #expect(stage.current == second)
        stage.leave(second)
        #expect(stage.current == nil)
    }

    @Test func barHidesGoingDownAndReturnsGoingUp() {
        let bar = HidingBar()
        for offset in stride(from: 0, through: 20, by: 5) { bar.scrolled(to: CGFloat(offset)) }
        #expect(!bar.isHidden)
        for offset in stride(from: 25, through: 400, by: 5) { bar.scrolled(to: CGFloat(offset)) }
        #expect(bar.isHidden)
        // A little back and forth isn't scrolling up.
        for offset in [390, 400, 385, 410] { bar.scrolled(to: CGFloat(offset)) }
        #expect(bar.isHidden)
        for offset in [400, 390, 380] { bar.scrolled(to: CGFloat(offset)) }
        #expect(!bar.isHidden)
        bar.scrolled(to: 500)
        #expect(bar.isHidden)
        bar.scrolled(to: 0)
        #expect(!bar.isHidden)
        bar.scrolled(to: 300)
        bar.show()
        bar.scrolled(to: 2000)
        #expect(!bar.isHidden)
    }

    /// A video that isn't in the stand-in feeds, as if opened from elsewhere.
    private func clip() throws -> Clip {
        let tweets = try ResponseParser.timeline(Fixtures.home).items.flatMap(\.entries).compactMap(\.tweet)
        var tweet = try #require(tweets.first { $0.media.contains { $0.kind != .photo } })
        let media = try #require(tweet.media.first)
        tweet.id = "9"
        return Clip(tweet: tweet, media: media)
    }

    private func answer(_ status: Int, _ body: String) -> String {
        let text = String(decoding: try! JSONEncoder().encode(body), as: UTF8.self)
        return """
        <script>webkit.messageHandlers.silver.postMessage({
          kind: "response", operation: "ImmersiveMedia", status: \(status), body: \(text),
          url: "https://x.com/i/api/graphql/a/ImmersiveMedia?variables=" + encodeURIComponent('{"pinned_tweet_id":"9"}'),
        });</script>
        """
    }

    @Test func nextVideosCanBeTwittersOwn() async throws {
        defer { HiddenPage.stub = nil }
        HiddenPagePool.shared.removeAll()
        HiddenPage.stub = { _ in answer(200, Fixtures.home) }
        let source = FeedSource.videos(id: "9", handle: "wren_example")
        let first = try clip()
        let reel = Reel(first: first, timeline: nil, next: .twitter, picks: FeedSession(source, patience: 40))
        #expect(reel.clips == [first])
        await reel.more()
        #expect(reel.clips.count == 2 && reel.clips.first == first && !reel.fellBack)
    }

    @Test func nextVideosFallBackToTheTimeline() async throws {
        defer { HiddenPage.stub = nil }
        HiddenPagePool.shared.removeAll()
        HiddenPage.stub = { _ in answer(429, "") }
        let source = FeedSource.videos(id: "9", handle: "wren_example")
        let reel = Reel(first: try clip(), timeline: nil, next: .twitter, picks: FeedSession(source, patience: 40))
        await reel.more()
        #expect(reel.clips.count == 1 && reel.fellBack)
    }

    @Test func swipingAwayNeedsAPullOrAFlick() {
        typealias Pager = ReelPager.Coordinator
        #expect(Pager.leaves(distance: 200, pace: 0) && Pager.leaves(distance: 40, pace: 900))
        #expect(!Pager.leaves(distance: 40, pace: 100) && !Pager.leaves(distance: 200, pace: -500))
    }

    @Test func videosStartMuted() {
        let playback = Playback()
        playback.play(URL(string: "https://example.invalid/a.mp4")!)
        #expect(playback.player?.isMuted == true)
        playback.isMuted = false
        #expect(playback.player?.isMuted == false)
        playback.stop()
        playback.play(URL(string: "https://example.invalid/a.mp4")!)
        #expect(playback.player?.isMuted == true)
        playback.stop()
    }

    @Test func videosEndUnlessTheyLoop() {
        let url = URL(string: "https://example.invalid/a.mp4")!
        let playback = Playback()
        playback.play(url)
        playback.reachedEnd()
        #expect(playback.hasEnded && !playback.isPlaying && playback.place == 0)
        playback.play(url)
        #expect(!playback.hasEnded && playback.isPlaying)
        playback.play(url, loops: true)
        playback.reachedEnd()
        #expect(!playback.hasEnded && playback.isPlaying)
        playback.stop()
    }

    @Test func gifsAlwaysLoop() throws {
        var media = try clip().media
        #expect(!VideoLoops.applies(to: media, "no-such-setting"))
        media.kind = .gif(URL(string: "https://example.invalid/a.mp4")!)
        #expect(VideoLoops.applies(to: media, "no-such-setting"))
    }

    @Test func openedTweetsAreKnownAlready() throws {
        let seen = SeenTweets()
        let home = try ResponseParser.timeline(Fixtures.home).items
        seen.remember(home)
        let thread = try ResponseParser.timeline(Fixtures.thread).items
        let id = "2005000000000000001"
        let row = try #require(seen.row(id))
        #expect(row.entries.first?.tweet?.id == id && row.entries.first?.tweet?.retweetedBy == nil)
        // The thread's own row takes its place only if they're the same one.
        #expect(thread.contains { $0.id == row.id })
        #expect(seen.row("1") == nil)
        // The app keeps them while it's away or short of memory.
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
        #expect(seen.row(id) != nil)
        seen.forget()
        #expect(seen.row(id) == nil)
    }

    @Test func readTweetsAreRememberedForYouOnly() throws {
        let defaults = defaults()
        let tweets = try ResponseParser.timeline(Fixtures.home).items.flatMap(\.entries).compactMap(\.tweet)
        let read = ReadTweets(defaults: defaults)
        #expect(read.hidden(in: .home(.forYou)).isEmpty)
        read.mark(Array(tweets.prefix(2)))
        read.save()
        // What a new launch of the app would see.
        let later = ReadTweets(defaults: defaults)
        #expect(later.hidden(in: .home(.forYou)) == Set(tweets.prefix(2).map(\.id)))
        #expect(later.hidden(in: .home(.following)).isEmpty && later.hidden(in: .bookmarks).isEmpty)
        defaults.set(false, forKey: ReadTweets.setting)
        #expect(later.hidden(in: .home(.forYou)).isEmpty)
        defaults.set(true, forKey: ReadTweets.setting)
        later.forget(Account.shared.currentID)
        #expect(later.hidden(in: .home(.forYou)).isEmpty)
    }

    @Test func onlyTheOldestTweetsAreDropped() throws {
        let seen = SeenTweets(limit: 4)
        var tweet = try #require(ResponseParser.timeline(Fixtures.home).items.first?.entries.first?.tweet)
        for id in 1...5 {
            tweet.id = String(id)
            seen.remember([FeedItem(entries: [.tweet(tweet)])])
        }
        #expect((1...5).map { seen.row(String($0)) != nil } == [false, false, true, true, true])
    }
}
}
