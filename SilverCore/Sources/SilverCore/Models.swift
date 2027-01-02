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
    public var isFollowed = false
    public var followsYou = false
    public var isMuted = false
    public var isBlocked = false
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

/// Who may reply to a tweet, where that isn't everyone.
public struct ReplyLimit: Hashable, Sendable {
    /// Whether Twitter says that the person using the app can't.
    public var excludesViewer: Bool
    public var reason: String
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
    public var isLiked = false
    public var isRetweeted = false
    public var isBookmarked = false
    /// A Community Note's text.
    public var note: [TextRun] = []
    /// The app it was sent from, such as "Twitter for iPhone".
    public var source: String?
    public var replyLimit: ReplyLimit?

    public var plainText: String { text.map(\.display).joined() }
    public var url: URL { URL(string: "https://twitter.com/\(author.handle)/status/\(id)")! }
}

public struct Trend: Hashable, Sendable {
    public var name: String
    public var context: String?
    public var detail: String?
    public var url: URL
}

public struct TweetList: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var summary: String?
    public var owner: User?
    public var members: Int
    public var isPrivate: Bool
    public var url: URL { URL(string: "https://twitter.com/i/lists/\(id)")! }
}

public struct Activity: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case like, retweet, follow, other }

    public var id: String
    public var kind: Kind
    public var message: String
    public var date: Date?
    public var users: [User]
    public var tweet: Tweet?
    public var url: URL?
}

/// One row of a feed: a single tweet, or several joined as a conversation.
public struct FeedItem: Identifiable, Hashable, Sendable {
    public enum Entry: Identifiable, Hashable, Sendable {
        case tweet(Tweet)
        case unavailable(id: String, message: String)
        case user(User)
        case trend(Trend)
        case list(TweetList)
        case activity(Activity)

        public var id: String {
            switch self {
            case .tweet(let tweet): tweet.retweetedBy.map { "\(tweet.id)-rt-\($0.id)" } ?? tweet.id
            case .unavailable(let id, _): id
            case .user(let user): "user-" + user.id
            case .trend(let trend): "trend-" + trend.name
            case .list(let list): "list-" + list.id
            case .activity(let activity): "activity-" + activity.id
            }
        }

        public var tweet: Tweet? {
            if case .tweet(let tweet) = self { tweet } else { nil }
        }
    }

    public var entries: [Entry]
    public var isPinned = false

    public init(entries: [Entry], isPinned: Bool = false) {
        self.entries = entries
        self.isPinned = isPinned
    }

    public var id: String { entries.map(\.id).joined(separator: "+") }
}

public struct TimelinePage: Sendable {
    public var items: [FeedItem] = []
    public var hasMore = false
    /// The site waits for a press on "Show more replies" before it loads them.
    public var waitsForPress = false
    public var adsRemoved = 0

    public init() {}
}
