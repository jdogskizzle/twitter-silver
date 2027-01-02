import SilverCore

/// Tweets that feeds have shown lately, so that opening one can show it at once.
///
/// Not an `NSCache`: iOS empties those when memory is short or the app is put away, just when these are needed.
@MainActor
final class SeenTweets {
    static let shared = SeenTweets()

    private var tweets: [String: Tweet] = [:]
    /// The oldest first.
    private var order: [String] = []
    private let limit: Int

    init(limit: Int = 2_000) { self.limit = limit }

    func remember(_ items: [FeedItem]) {
        for entry in items.flatMap(\.entries) {
            switch entry {
            case .tweet(let tweet): remember(tweet)
            case .activity(let activity): if let tweet = activity.tweet { remember(tweet) }
            case .unavailable, .user, .trend, .list: break
            }
        }
        guard order.count > limit else { return }
        let excess = order.count - limit * 3 / 4
        for id in order.prefix(excess) { tweets[id] = nil }
        order.removeFirst(excess)
    }

    func remember(_ tweet: Tweet) {
        // A quoted tweet comes without what it quotes itself, so a whole one is better.
        if case .tweet(let inner)? = tweet.quote, tweets[inner.id] == nil { keep(inner) }
        keep(tweet)
    }

    /// The row a thread starts with. The same as the thread's own row for it, so that it stays put when that arrives.
    func row(_ id: String) -> FeedItem? {
        guard var tweet = tweets[id] else { return nil }
        tweet.retweetedBy = nil
        return FeedItem(entries: [.tweet(tweet)])
    }

    /// For changing accounts, as tweets say whether this account liked them.
    func forget() {
        tweets = [:]
        order = []
    }

    private func keep(_ tweet: Tweet) {
        if tweets.updateValue(tweet, forKey: tweet.id) == nil { order.append(tweet.id) }
    }
}
