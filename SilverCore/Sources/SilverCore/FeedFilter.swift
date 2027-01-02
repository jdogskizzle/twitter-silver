import Foundation

extension Tweet {
    /// Everyone whose words this shows: its author, whoever Retweeted it, and the author of a quoted Tweet.
    public var voices: [String] {
        var handles = [author.handle]
        if let retweetedBy { handles.append(retweetedBy.handle) }
        if case .tweet(let inner)? = quote { handles.append(inner.author.handle) }
        return handles.map { $0.lowercased() }
    }

    var quoted: Tweet? {
        if case .tweet(let inner)? = quote { inner } else { nil }
    }
}

extension FeedItem {
    /// This row without the accounts given in lower case, or `nil` if nothing is left of it.
    public func without(_ handles: Set<String>, keeping focus: String? = nil) -> FeedItem? {
        guard !handles.isEmpty else { return self }
        let left = entries.filter { entry in
            guard let tweet = entry.tweet, tweet.id != focus else { return true }
            return handles.isDisjoint(with: tweet.voices)
        }
        if left.count == entries.count { return self }
        var item = self
        item.entries = left
        return left.isEmpty ? nil : item
    }
}

/// One video and the tweet it came with.
public struct Clip: Identifiable, Hashable, Sendable {
    public let tweet: Tweet
    public let media: Media
    public var id: String { "\(tweet.id)-\(media.id)" }

    public init(tweet: Tweet, media: Media) {
        self.tweet = tweet
        self.media = media
    }

    /// The clip itself, then every video after it in the feed.
    public static func queue(from first: Clip, in items: [FeedItem]) -> [Clip] {
        let all = all(in: items)
        var seen: Set<String> = [first.id]
        guard let start = all.firstIndex(where: { $0.id == first.id }) else {
            return [first] + clips(first.tweet).drop { $0.id != first.id }.filter { seen.insert($0.id).inserted }
        }
        return [first] + all[start...].filter { seen.insert($0.id).inserted }
    }

    public static func all(in items: [FeedItem]) -> [Clip] {
        items.flatMap(\.entries).compactMap(\.tweet).flatMap { [$0, $0.quoted].compactMap { $0 } }.flatMap(clips)
    }

    private static func clips(_ tweet: Tweet) -> [Clip] {
        tweet.media.compactMap { media in
            if case .video = media.kind { Clip(tweet: tweet, media: media) } else { nil }
        }
    }
}
