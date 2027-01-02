import Foundation

/// A response the injected script copied from the site's own traffic.
public struct CapturedResponse: Sendable {
    public var operation: String
    public var url: String
    public var status: Int
    public var requestBody: String?
    public var body: String

    public init(operation: String, url: String, status: Int, requestBody: String? = nil, body: String) {
        self.operation = operation
        self.url = url
        self.status = status
        self.requestBody = requestBody
        self.body = body
    }

    /// Read out of the page itself rather than from a request.
    public static let embedded = "Embedded"
    public var isEmbedded: Bool { operation == Self.embedded }

    /// The query's variables, which sit in the URL for GET and in the body for POST.
    func variable(_ name: String) -> String? {
        let inURL = URLComponents(string: url)?.queryItems?.first { $0.name == "variables" }?.value
        let variables = inURL.flatMap(JSON.init(text:)) ?? requestBody.flatMap(JSON.init(text:))?["variables"]
        return variables?[name].string
    }
}

/// Where a feed comes from, and which of the site's requests belong to it.
public enum FeedSource: Hashable, Sendable {
    public enum HomeTab: Int, Hashable, Sendable, CaseIterable { case forYou, following }
    public enum ProfileTab: String, Hashable, Sendable, CaseIterable { case tweets, replies, media, likes }
    public enum SearchTab: Hashable, Sendable, CaseIterable { case top, latest, people, media }
    public enum ActivityTab: Hashable, Sendable, CaseIterable { case all, mentions }

    case home(HomeTab)
    case thread(id: String)
    case profile(handle: String, ProfileTab)
    case search(String, SearchTab)
    case explore
    case activity(ActivityTab)
    case bookmarks
    case lists(handle: String)
    case list(id: String)
    case community(id: String)
    case followers(handle: String)
    case following(handle: String)
    case retweeters(id: String)
    case likers(id: String)
    /// What Twitter plays after a video: the site's own full screen viewer.
    case videos(id: String, handle: String)

    public var url: URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "x.com"
        switch self {
        case .home: parts.path = "/home"
        case .thread(let id): parts.path = "/i/status/\(id)"
        case .profile(let handle, let tab):
            let suffix = switch tab {
            case .tweets: ""
            case .replies: "/with_replies"
            case .media: "/media"
            case .likes: "/likes"
            }
            parts.path = "/\(handle)\(suffix)"
        case .search(let query, let tab):
            parts.path = "/search"
            parts.queryItems = [.init(name: "q", value: query), .init(name: "src", value: "typed_query")]
            let filter: String? = switch tab {
            case .top: nil
            case .latest: "live"
            case .people: "user"
            case .media: "media"
            }
            if let filter { parts.queryItems?.append(.init(name: "f", value: filter)) }
            // A bare "+" would be read as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        case .explore: parts.path = "/explore/tabs/trending"
        case .activity(let tab): parts.path = tab == .all ? "/notifications" : "/notifications/mentions"
        case .bookmarks: parts.path = "/i/bookmarks"
        case .lists(let handle): parts.path = "/\(handle)/lists"
        case .list(let id): parts.path = "/i/lists/\(id)"
        case .community(let id): parts.path = "/i/communities/\(id)"
        case .followers(let handle): parts.path = "/\(handle)/followers"
        case .following(let handle): parts.path = "/\(handle)/following"
        case .retweeters(let id): parts.path = "/i/status/\(id)/retweets"
        case .likers(let id): parts.path = "/i/status/\(id)/likes"
        case .videos(let id, let handle):
            parts.path = "/\(handle)/status/\(id)/mediaviewer"
            parts.queryItems = [.init(name: "currentTweet", value: id), .init(name: "currentTweetUser", value: handle)]
        }
        return parts.url!
    }

    public var isThread: Bool { if case .thread = self { true } else { false } }

    public func accepts(_ response: CapturedResponse) -> Bool {
        if response.isEmbedded { return acceptsEmbedded(response) }
        let operation = response.operation
        switch self {
        case .home(.forYou): return operation == "HomeTimeline"
        case .home(.following): return operation == "HomeLatestTimeline"
        case .thread(let id): return operation == "TweetDetail" && response.variable("focalTweetId") == id
        case .profile(_, let tab):
            switch tab {
            case .tweets: return ["UserOriginalsTimeline", "UserTweets"].contains(operation)
            case .replies: return ["UserRepliesTimeline", "UserTweetsAndReplies"].contains(operation)
            case .media: return ["UserMedia", "UserVideoTimeline"].contains(operation)
            case .likes: return operation == "Likes"
            }
        case .search(let query, _): return operation == "SearchTimeline" && response.variable("rawQuery") == query
        case .explore: return ["ExplorePage", "GenericTimelineById"].contains(operation)
        case .activity(let tab):
            guard operation == "NotificationsTimeline" else { return false }
            return (response.variable("timeline_type") == "Mentions") == (tab == .mentions)
        case .bookmarks: return operation == "Bookmarks"
        case .lists: return ["ListsManagementPageTimeline", "CombinedLists", "ListOwnerships"].contains(operation)
        case .list(let id): return operation == "ListLatestTweetsTimeline" && response.variable("listId") == id
        case .community(let id): return operation == "CommunityTweetsTimeline" && response.variable("communityId") == id
        case .followers: return operation == "Followers"
        case .following: return operation == "Following"
        case .retweeters(let id): return operation == "Retweeters" && response.variable("tweetId") == id
        case .likers(let id): return operation == "Favoriters" && response.variable("tweetId") == id
        case .videos(let id, _): return operation == "ImmersiveMedia" && response.variable("pinned_tweet_id") == id
        }
    }

    /// The site's new design writes the first results into the page instead of fetching them.
    private func acceptsEmbedded(_ response: CapturedResponse) -> Bool {
        guard let parts = URLComponents(string: response.url) else { return false }
        switch self {
        case .home: return false  // Nothing says which of the two tabs it holds.
        case .videos: return false  // It may as well hold the replies.
        case .thread(let id): return parts.path.hasSuffix("/status/\(id)")
        case .search(let query, _): return parts.queryItems?.contains { $0.name == "q" && $0.value == query } == true
        default: return parts.path.lowercased() == url.path.lowercased()
        }
    }

    public func acceptsProfile(_ response: CapturedResponse) -> Bool {
        guard case .profile(let handle, _) = self, response.operation == "UserByScreenName" else { return false }
        return response.variable("screen_name")?.lowercased() == handle.lowercased()
    }

    /// Whether this is a later page of a timeline rather than its start.
    public static func isContinuation(_ response: CapturedResponse) -> Bool {
        response.variable("cursor") != nil
    }

    /// Whether a timeline response is for the account already on screen.
    public func matches(_ response: CapturedResponse, userID: String?) -> Bool {
        guard case .profile = self, let userID, let requested = response.variable("userId") else { return true }
        return requested == userID
    }
}
