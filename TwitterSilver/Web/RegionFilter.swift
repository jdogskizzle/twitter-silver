import Combine
import Foundation
import SilverCore

/// Keeps accounts based in chosen countries off the timelines.
@MainActor
final class RegionFilter: ObservableObject {
    static let shared = RegionFilter()

    /// The places to hide, as `Country.id`.
    @Published var blocked: Set<String> {
        didSet {
            defaults.set(blocked.sorted(), forKey: "blockedRegions")
            hidden = CountryBook.shared.handles(in: blocked)
        }
    }
    /// Covers a Tweet until its author's country is known.
    @Published var waits: Bool {
        didSet { defaults.set(waits, forKey: "waitsForRegion") }
    }
    /// Accounts found to be in those places so far, in lower case.
    @Published private(set) var hidden: Set<String> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let blocked = Set(defaults.stringArray(forKey: "blockedRegions") ?? [])
        self.blocked = blocked
        waits = defaults.bool(forKey: "waitsForRegion")
        hidden = CountryBook.shared.handles(in: blocked)
    }

    func learned(_ country: Country?, of handle: String) {
        if let country, blocked.contains(country.id) { hidden.insert(handle) }
    }

    /// What's left of a feed. The person's own Tweets always stay.
    func apply(to items: [FeedItem], of source: FeedSource, keeping focus: String?) -> [FeedItem] {
        guard !blocked.isEmpty, source.isFiltered else { return items }
        let hidden = hidden.subtracting([Account.shared.handle?.lowercased() ?? ""])
        return items.compactMap { $0.without(hidden, keeping: focus) }
    }
}

extension FeedSource {
    /// Timelines other people fill. An account's own page, and what the person saved, are shown whole.
    var isFiltered: Bool {
        switch self {
        case .home, .thread, .search, .explore, .list, .community, .videos: true
        case .profile, .activity, .bookmarks, .lists, .followers, .following, .retweeters, .likers: false
        }
    }
}
