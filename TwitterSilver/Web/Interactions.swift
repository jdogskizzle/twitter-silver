import Combine
import Foundation
import SilverCore

/// Unread counts, as the site last reported them.
@MainActor
final class Badges: ObservableObject {
    static let shared = Badges()
    @Published private(set) var notifications = 0
    @Published private(set) var messages = 0

    func update(_ counts: (notifications: Int, messages: Int)) {
        if notifications != counts.notifications { notifications = counts.notifications }
        if messages != counts.messages { messages = counts.messages }
    }

    func sawNotifications() { notifications = 0 }
}

/// What the person has done to tweets and accounts since they were loaded. Shown at once, and
/// taken back if Twitter refuses.
@MainActor
final class Interactions: ObservableObject {
    static let shared = Interactions()

    enum Kind: String { case like, retweet, bookmark, follow }

    private struct Key: Hashable {
        let kind: Kind
        let id: String
    }

    @Published private var changes: [Key: Bool] = [:]
    /// Increases with each tap, so that an old failure doesn't undo a newer tap.
    private var taps: [Key: Int] = [:]

    func isOn(_ kind: Kind, _ tweet: Tweet) -> Bool {
        changes[Key(kind: kind, id: tweet.id)] ?? original(kind, tweet)
    }

    func isFollowing(_ user: User) -> Bool {
        changes[Key(kind: .follow, id: user.id)] ?? user.isFollowed
    }

    /// The tweet's own count, adjusted for what has changed since.
    func count(_ kind: Kind, _ tweet: Tweet) -> Int {
        let count = kind == .like ? tweet.likes : tweet.retweets + tweet.quotes
        let (now, before) = (isOn(kind, tweet), original(kind, tweet))
        return now == before ? count : max(0, count + (now ? 1 : -1))
    }

    func toggle(_ kind: Kind, _ tweet: Tweet) {
        Haptics.tap()
        change(kind, id: tweet.id, to: !isOn(kind, tweet), page: FeedSource.thread(id: tweet.id).url)
    }

    func toggleFollow(_ user: User) {
        Haptics.tap()
        change(.follow, id: user.id, to: !isFollowing(user), page: FeedSource.profile(handle: user.handle, .tweets).url)
    }

    func forget() {
        changes = [:]
        taps = [:]
    }

    private func original(_ kind: Kind, _ tweet: Tweet) -> Bool {
        switch kind {
        case .like: tweet.isLiked
        case .retweet: tweet.isRetweeted
        case .bookmark: tweet.isBookmarked
        case .follow: false
        }
    }

    private func change(_ kind: Kind, id: String, to isOn: Bool, page: URL) {
        let key = Key(kind: kind, id: id)
        let before = changes[key]
        changes[key] = isOn
        let tap = (taps[key] ?? 0) + 1
        taps[key] = tap
        #if DEBUG
        if Demo.isOn { return }
        #endif
        Task {
            do {
                try await SiteActions.shared.set(kind, id: id, to: isOn, page: page)
            } catch {
                guard taps[key] == tap else { return }
                changes[key] = before
                Haptics.failed()
                Presenter.shared.report(.init(title: title(kind, isOn), message: error.localizedDescription, page: page))
            }
        }
    }

    private func title(_ kind: Kind, _ isOn: Bool) -> String {
        switch (kind, isOn) {
        case (.like, true): "Couldn’t like this Tweet"
        case (.like, false): "Couldn’t unlike this Tweet"
        case (.retweet, true): "Couldn’t Retweet"
        case (.retweet, false): "Couldn’t undo the Retweet"
        case (.bookmark, true): "Couldn’t bookmark this Tweet"
        case (.bookmark, false): "Couldn’t remove the bookmark"
        case (.follow, true): "Couldn’t follow this account"
        case (.follow, false): "Couldn’t unfollow this account"
        }
    }
}
