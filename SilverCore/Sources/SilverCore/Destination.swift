import Foundation

/// A place inside the app that a link can lead to.
public enum Destination: Hashable, Sendable {
    case thread(id: String)
    case profile(handle: String)
    case search(String)
    case feed(FeedSource, title: String)

    private static let hosts: Set<String> = ["x.com", "www.x.com", "mobile.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com"]
    private static let reserved: Set<String> = [
        "home", "explore", "search", "settings", "notifications", "messages", "i", "login", "logout",
        "signup", "compose", "hashtag", "tos", "privacy", "about", "jobs", "intent", "share", "download",
    ]

    /// Gives `nil` for links that should open in the browser.
    public init?(_ url: URL) {
        guard url.scheme == "https" || url.scheme == "http",
              let host = url.host?.lowercased(), Self.hosts.contains(host) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)

        if let index = parts.firstIndex(where: { $0 == "status" || $0 == "statuses" }),
           index >= 1, index + 1 < parts.count, parts[index + 1].allSatisfy(\.isNumber) {
            let id = parts[index + 1]
            switch index + 2 < parts.count ? parts[index + 2] : "" {
            case "retweets", "reposts": self = .feed(.retweeters(id: id), title: "Retweeted by")
            case "likes": self = .feed(.likers(id: id), title: "Liked by")
            case "quotes": self = .feed(.search("quoted_tweet_id:\(id)", .latest), title: "Quote Tweets")
            default: self = .thread(id: id)
            }
        } else if parts.count >= 3, parts[0] == "i", parts[1] == "lists", parts[2].allSatisfy(\.isNumber) {
            self = .feed(.list(id: parts[2]), title: "List")
        } else if parts.count >= 3, parts[0] == "i", parts[1] == "communities", parts[2].allSatisfy(\.isNumber) {
            self = .feed(.community(id: parts[2]), title: "Community")
        } else if parts == ["i", "bookmarks"] {
            self = .feed(.bookmarks, title: "Bookmarks")
        } else if parts.count == 2, !Self.reserved.contains(parts[0].lowercased()), Self.isHandle(parts[0]),
                  ["followers", "verified_followers", "following", "lists"].contains(parts[1]) {
            switch parts[1] {
            case "following": self = .feed(.following(handle: parts[0]), title: "Following")
            case "lists": self = .feed(.lists(handle: parts[0]), title: "Lists")
            default: self = .feed(.followers(handle: parts[0]), title: "Followers")
            }
        } else if parts.count == 2, parts[0] == "hashtag" {
            self = .search("#" + parts[1])
        } else if parts == ["search"],
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "q" })?.value, !query.isEmpty {
            self = .search(query)
        } else if parts.count == 1, !Self.reserved.contains(parts[0].lowercased()), Self.isHandle(parts[0]) {
            self = .profile(handle: parts[0])
        } else {
            return nil
        }
    }

    public static func isHandle(_ text: String) -> Bool {
        (1...15).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }
}

extension TextRun {
    /// Every tappable run is expressed as a URL, so that one handler covers them all.
    public var linkURL: URL? {
        switch self {
        case .text: nil
        case .link(_, let url): url
        case .mention(let handle): URL(string: "https://twitter.com/\(handle)")
        case .tag(let tag):
            FeedSource.search(tag, .top).url
        }
    }
}
