#if DEBUG
import Foundation
import SilverCore
import SilverFixtures

/// Invented tweets, for working on the interface without an account. Launch with `-demo`.
enum Demo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-demo")

    /// A screen to start on, given as `-open https://twitter.com/…`.
    static var start: Destination? {
        UserDefaults.standard.string(forKey: "open").flatMap(URL.init(string:)).flatMap(Destination.init)
    }

    /// With `-slow`, replies never arrive, which shows what a tweet looks like until they do.
    static let isSlow = ProcessInfo.processInfo.arguments.contains("-slow")

    /// True the first time only, so that going back from that screen works.
    @MainActor static func takeStart() -> Bool {
        defer { didStart = true }
        return !didStart
    }
    @MainActor private static var didStart = false

    static func timeline(for source: FeedSource) -> TimelinePage {
        let text = switch source {
        case .home, .search, .bookmarks, .list, .community, .videos: Fixtures.home
        case .explore: Fixtures.explore
        case .activity: Fixtures.activity
        case .lists: Fixtures.lists
        case .followers, .following, .retweeters, .likers: Fixtures.people
        case .thread(id: "2005000000000000010"): Fixtures.quietThread
        case .thread: Fixtures.thread
        case .profile: Fixtures.userTweets
        }
        var page = (try? ResponseParser.timeline(text)) ?? TimelinePage()
        page.hasMore = false
        return page
    }

    /// The tab to start on, given as `-tab activity`.
    static var tab: String? { UserDefaults.standard.string(forKey: "tab") }

    static func country(of handle: String) -> Country? {
        switch handle {
        case "wren_example": Country(name: "United Kingdom", isCertain: true)
        case "harbourheron": Country(name: "Netherlands", isCertain: false)
        default: Country(name: "West Asia", isCertain: true)
        }
    }

    static var profile: User? { try? ResponseParser.profile(Fixtures.profile) }
}
#endif
