import Foundation

public struct User: Identifiable, Hashable, Sendable {
    public enum Badge: Hashable, Sendable { case blue, business, government }

    public var id: String
    public var name: String
    public var handle: String
    public var avatarURL: URL?
    public var bannerURL: URL?
    public var bio: [TextRun] = []
    public var location: String?
    public var website: TextRun?
    public var joined: String?
    public var followers: Int?
    public var following: Int?
    public var tweetCount: Int?
    public var badge: Badge?
    public var isProtected = false
}

public enum TextRun: Hashable, Sendable {
    case text(String)
    case link(display: String, url: URL)
    case mention(String)
    /// A hashtag or cashtag, with its leading symbol.
    case tag(String)

    public var display: String {
        switch self {
        case .text(let text), .tag(let text): text
        case .link(let display, _): display
        case .mention(let handle): "@" + handle
        }
    }
}

public struct Media: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case photo
        case video(URL)
        case gif(URL)
    }

    public var id: String
    public var kind: Kind
    public var previewURL: URL
    public var aspectRatio: Double
    public var altText: String?
    public var duration: TimeInterval?
}

public struct LinkCard: Hashable, Sendable {
    public var title: String
    public var summary: String?
    public var domain: String
    public var imageURL: URL?
    public var url: URL
}

public struct Poll: Hashable, Sendable {
    public struct Choice: Hashable, Sendable {
        public var label: String
        public var votes: Int
    }

    public var choices: [Choice]
    public var isFinal: Bool
    public var totalVotes: Int { choices.reduce(0) { $0 + $1.votes } }
}

public indirect enum Quote: Hashable, Sendable {
    case tweet(Tweet)
    case unavailable(String)
}

public struct Tweet: Identifiable, Hashable, Sendable {
    public var id: String
    public var author: User
    public var text: [TextRun]
    public var date: Date?
    public var replyingTo: String?
    public var media: [Media] = []
    public var card: LinkCard?
    public var poll: Poll?
    public var quote: Quote?
    public var retweetedBy: User?
    public var replies = 0
    public var retweets = 0
    public var quotes = 0
    public var likes = 0
    public var views: Int?

    public var plainText: String { text.map(\.display).joined() }
    public var url: URL { URL(string: "https://twitter.com/\(author.handle)/status/\(id)")! }
}

/// One row of a feed: a single tweet, or several joined as a conversation.
public struct FeedItem: Identifiable, Hashable, Sendable {
    public enum Entry: Identifiable, Hashable, Sendable {
        case tweet(Tweet)
        case unavailable(id: String, message: String)

        public var id: String {
            switch self {
            case .tweet(let tweet): tweet.retweetedBy.map { "\(tweet.id)-rt-\($0.id)" } ?? tweet.id
            case .unavailable(let id, _): id
            }
        }

        public var tweet: Tweet? {
            if case .tweet(let tweet) = self { tweet } else { nil }
        }
    }

    public var entries: [Entry]
    public var isPinned = false

    public var id: String { entries.map(\.id).joined(separator: "+") }
}

public struct TimelinePage: Sendable {
    public var items: [FeedItem] = []
    public var hasMore = false
    public var adsRemoved = 0

    public init() {}
}
