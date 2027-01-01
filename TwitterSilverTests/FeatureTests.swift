import Foundation
import SilverCore
import SilverFixtures
import Testing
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

    @Test func onlyTheMostCentralVideoPlays() {
        let stage = VideoStage()
        let (top, middle) = (UUID(), UUID())
        stage.report(top, at: CGRect(x: 0, y: 100, width: 300, height: 200), in: 800)
        #expect(stage.current == top)
        stage.report(middle, at: CGRect(x: 0, y: 320, width: 300, height: 200), in: 800)
        #expect(stage.current == middle)
        stage.audible = URL(string: "https://example.com/a")
        stage.report(middle, at: CGRect(x: 0, y: 700, width: 300, height: 200), in: 800)
        #expect(stage.current == top && stage.audible == nil)
        stage.isSuspended = true
        #expect(stage.current == nil)
        stage.isSuspended = false
        stage.leave(top)
        #expect(stage.current == nil)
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
        seen.forget()
        #expect(seen.row(id) == nil)
    }
}
}
