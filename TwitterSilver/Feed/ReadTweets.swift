import Foundation
import SilverCore
import SwiftUI

/// Which tweets have been on screen long enough to read, kept for each account between launches.
@MainActor
final class ReadTweets {
    static let shared = ReadTweets()
    static let setting = "hidesReadTweets"

    private let defaults: UserDefaults
    private let limit: Int
    private var account: UUID?
    private var ids: Set<String> = []
    /// The oldest first.
    private var order: [String] = []
    private var unsaved = 0

    init(defaults: UserDefaults = .standard, limit: Int = 6_000) {
        self.defaults = defaults
        self.limit = limit
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    func mark(_ tweets: [Tweet]) {
        open()
        for tweet in tweets where ids.insert(tweet.id).inserted {
            order.append(tweet.id)
            unsaved += 1
        }
        if order.count > limit {
            let excess = order.count - limit * 9 / 10
            ids.subtract(order.prefix(excess))
            order.removeFirst(excess)
        }
        if unsaved >= 20 { save() }
    }

    /// What a feed should leave out: nothing but on "For you", as the others are in order of time.
    func hidden(in source: FeedSource) -> Set<String> {
        guard source == .home(.forYou), defaults.object(forKey: Self.setting) as? Bool ?? true else { return [] }
        open()
        return ids
    }

    func save() {
        guard let account, unsaved > 0 else { return }
        defaults.set(order, forKey: key(account))
        unsaved = 0
    }

    /// For logging out.
    func forget(_ account: UUID) {
        defaults.removeObject(forKey: key(account))
        if self.account == account { self.account = nil }
    }

    /// Changes over to the account in use.
    private func open() {
        let current = Account.shared.currentID
        guard account != current else { return }
        save()
        account = current
        order = defaults.stringArray(forKey: key(current)) ?? []
        ids = Set(order)
        unsaved = 0
    }

    private func key(_ account: UUID) -> String { "read-" + account.uuidString }
}

extension View {
    /// Counts a row's tweets as read once it has been in view for a second.
    func marksRead(_ item: FeedItem) -> some View { modifier(ReadMarker(item: item)) }
}

private struct ReadMarker: ViewModifier {
    let item: FeedItem
    @Environment(\.isOnScreen) private var isOnScreen

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { space in
                let frame = space.frame(in: .global)
                let height = UIScreen.main.bounds.height
                // Rows are made a little before they come into view, which mustn't count.
                let isInView = isOnScreen && frame.minY < height * 0.7 && frame.maxY > height * 0.25
                Color.clear.task(id: isInView) {
                    guard isInView, (try? await Task.sleep(nanoseconds: 1_000_000_000)) != nil else { return }
                    ReadTweets.shared.mark(item.entries.compactMap(\.tweet))
                }
            }
        }
    }
}
