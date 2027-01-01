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
    public enum ProfileTab: String, Hashable, Sendable, CaseIterable { case tweets, replies, media }
    public enum SearchTab: Hashable, Sendable, CaseIterable { case top, latest }

    case home(HomeTab)
    case thread(id: String)
    case profile(handle: String, ProfileTab)
    case search(String, SearchTab)

    public var url: URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "x.com"
        switch self {
        case .home:
            parts.path = "/home"
        case .thread(let id):
            parts.path = "/i/status/\(id)"
        case .profile(let handle, let tab):
            let suffix = switch tab {
            case .tweets: ""
            case .replies: "/with_replies"
            case .media: "/media"
            }
            parts.path = "/\(handle)\(suffix)"
        case .search(let query, let tab):
            parts.path = "/search"
            parts.queryItems = [.init(name: "q", value: query), .init(name: "src", value: "typed_query")]
            if tab == .latest { parts.queryItems?.append(.init(name: "f", value: "live")) }
            // A bare "+" would be read as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return parts.url!
    }

    public func accepts(_ response: CapturedResponse) -> Bool {
        switch self {
        case .home(.forYou):
            response.operation == "HomeTimeline"
        case .home(.following):
            response.operation == "HomeLatestTimeline"
        case .thread(let id):
            response.operation == "TweetDetail" && response.variable("focalTweetId") == id
        case .profile(_, let tab):
            switch tab {
            case .tweets: response.operation == "UserTweets"
            case .replies: response.operation == "UserTweetsAndReplies"
            case .media: response.operation == "UserMedia"
            }
        case .search(let query, _):
            response.operation == "SearchTimeline" && response.variable("rawQuery") == query
        }
    }

    public func acceptsProfile(_ response: CapturedResponse) -> Bool {
        guard case .profile(let handle, _) = self, response.operation == "UserByScreenName" else { return false }
        return response.variable("screen_name")?.lowercased() == handle.lowercased()
    }

    /// Whether a timeline response is for the account already on screen.
    public func matches(_ response: CapturedResponse, userID: String?) -> Bool {
        guard case .profile = self, let userID, let requested = response.variable("userId") else { return true }
        return requested == userID
    }
}
