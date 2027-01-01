import Foundation
import SilverCore

/// Tweets that feeds have shown lately, so that opening one can show it at once.
@MainActor
final class SeenTweets {
    static let shared = SeenTweets()

    private final class Box {
        let tweet: Tweet
        init(_ tweet: Tweet) { self.tweet = tweet }
    }

    private let tweets: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 2_000
        return cache
    }()

    func remember(_ items: [FeedItem]) {
        for entry in items.flatMap(\.entries) {
            switch entry {
            case .tweet(let tweet): remember(tweet)
            case .activity(let activity): if let tweet = activity.tweet { remember(tweet) }
            case .unavailable, .user, .trend, .list: break
            }
        }
    }

    /// The row a thread starts with. The same as the thread's own row for it, so that it stays put when that arrives.
    func row(_ id: String) -> FeedItem? {
        guard var tweet = tweets.object(forKey: id as NSString)?.tweet else { return nil }
        tweet.retweetedBy = nil
        return FeedItem(entries: [.tweet(tweet)])
    }

    /// For changing accounts, as tweets say whether this account liked them.
    func forget() { tweets.removeAllObjects() }

    private func remember(_ tweet: Tweet) {
        if case .tweet(let inner)? = tweet.quote, tweets.object(forKey: inner.id as NSString) == nil {
            // A quoted tweet comes without what it quotes itself, so a whole one is better.
            tweets.setObject(Box(inner), forKey: inner.id as NSString)
        }
        tweets.setObject(Box(tweet), forKey: tweet.id as NSString)
    }
}
