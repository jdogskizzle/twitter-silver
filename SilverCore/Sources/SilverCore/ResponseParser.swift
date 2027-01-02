import Foundation

public enum ResponseError: Error, Hashable, Sendable {
    case unreadable
    case message(String)
}

public enum ResponseParser {
    public static func timeline(_ text: String) throws(ResponseError) -> TimelinePage {
        guard let root = JSON(text: text) else { throw .unreadable }
        // Every kind of timeline nests the same instruction list at a different path.
        guard let instructions = root["data"].first("instructions") else {
            throw root["errors"].array.first?["message"].nonEmptyString.map(ResponseError.message) ?? .unreadable
        }

        var page = TimelinePage()
        for instruction in instructions.array {
            // The site's new design names them by `__typename` instead.
            switch instruction["type"].string ?? instruction["__typename"].string {
            case "TimelinePinEntry":
                add(instruction["entry"], to: &page, pinned: true)
            case "TimelineAddEntries":
                for entry in instruction["entries"].array { add(entry, to: &page) }
            case "TimelineReplaceEntry":
                add(instruction["entry"], to: &page)
            case "TimelineAddToModule":
                addModule(instruction["moduleItems"].array, separately: true, to: &page)
            default:
                continue
            }
        }
        return page
    }

    /// The account from a profile lookup. Throws a readable message when it can't be shown.
    public static func profile(_ text: String) throws(ResponseError) -> User {
        guard let root = JSON(text: text) else { throw .unreadable }
        let result = root["data"]["user"].exists
            ? root["data"]["user"]["result"] : root["data"]["user_result_by_screen_name"]["result"]
        if let user = TweetParser.user(result) { return user }
        if result["__typename"].string == "UserUnavailable" {
            throw .message(result["reason"].string == "Suspended" ? "Account suspended" : "This account is unavailable")
        }
        if let message = root["errors"].array.first?["message"].nonEmptyString { throw .message(message) }
        guard root["data"].exists else { throw .unreadable }
        throw .message("This account doesn’t exist")
    }

    /// Suggestions the site mixes in.
    private static let skipped = ["who-to-follow", "similar-to", "tweetdetailrelatedtweets", "community-to-join", "list-to-follow"]

    private static func add(_ entry: JSON, to page: inout TimelinePage, pinned: Bool = false) {
        let content = entry["content"]
        let entryID = entry["entryId"].string ?? ""

        if let cursor = content["cursorType"].string ?? content["itemContent"]["cursorType"].string {
            // Lists of people mark their end with a cursor of zero.
            let value = content["value"].string ?? content["itemContent"]["value"].string ?? ""
            if ["Bottom", "ShowMoreThreads"].contains(cursor), !value.hasPrefix("0|") {
                page.hasMore = true
                page.waitsForPress = cursor == "ShowMoreThreads"
            }
            return
        }
        if skipped.contains(where: entryID.hasPrefix) { return }
        if content["items"].exists {
            if entryID.hasPrefix("promoted") {
                page.adsRemoved += 1
            } else {
                addModule(content["items"].array, separately: entryID.contains("grid"), to: &page)
            }
            return
        }
        if let parsed = parse(content["itemContent"], id: entryID, page: &page) {
            page.items.append(FeedItem(entries: [parsed], isPinned: pinned))
        }
    }

    /// A module is a conversation, except for media grids, whose tweets are unrelated.
    private static func addModule(_ items: [JSON], separately: Bool, to page: inout TimelinePage) {
        var entries: [FeedItem.Entry] = []
        for item in items {
            if let parsed = parse(item["item"]["itemContent"], id: item["entryId"].string ?? "", page: &page) {
                entries.append(parsed)
            }
        }
        if separately || entries.contains(where: { $0.isStandalone }) {
            page.items += entries.map { FeedItem(entries: [$0]) }
        } else if !entries.isEmpty {
            page.items.append(FeedItem(entries: entries))
        }
    }

    private static func parse(_ content: JSON, id: String, page: inout TimelinePage) -> FeedItem.Entry? {
        guard content["tweet_results"].exists else {
            return content["promotedMetadata"].exists ? nil : other(content)
        }
        if content["promotedMetadata"].exists || id.hasPrefix("promoted") {
            page.adsRemoved += 1
            return nil
        }
        return TweetParser.entry(content["tweet_results"]["result"], fallbackID: id)
    }

    private static func other(_ content: JSON) -> FeedItem.Entry? {
        if content["user_results"].exists {
            return TweetParser.user(content["user_results"]["result"]).map { .user($0) }
        }
        if content["notification_icon"].exists { return activity(content).map { .activity($0) } }
        if content["list"].exists { return list(content["list"]).map { .list($0) } }
        if content["trend_metadata"].exists, !content["promoted_metadata"].exists, !content["promotedMetadata"].exists,
           let name = content["name"].nonEmptyString {
            let metadata = content["trend_metadata"]
            return .trend(Trend(
                name: name,
                context: metadata["domain_context"].nonEmptyString.map(TweetParser.birdLanguage),
                detail: metadata["meta_description"].nonEmptyString.map(TweetParser.birdLanguage),
                url: FeedSource.search(name, .top).url))
        }
        return nil
    }

    private static func list(_ node: JSON) -> TweetList? {
        guard let id = node["id_str"].string, let name = node["name"].nonEmptyString else { return nil }
        return TweetList(
            id: id, name: name, summary: node["description"].nonEmptyString,
            owner: TweetParser.user(node["user_results"]["result"]),
            members: node["member_count"].int ?? 0, isPrivate: node["mode"].string == "Private")
    }

    private static func activity(_ node: JSON) -> Activity? {
        guard let id = node["id"].string, let text = node["rich_message"]["text"].nonEmptyString else { return nil }
        let template = node["template"]
        let users = template["from_users"].array.compactMap { TweetParser.user($0["user_results"]["result"]) }
        let tweet = template["target_objects"].array.lazy
            .compactMap { TweetParser.tweet($0["tweet_results"]["result"]) }.first
        let kind: Activity.Kind = switch node["notification_icon"].string {
        case "heart_icon": .like
        case "retweet_icon", "repost_icon": .retweet
        case "person_icon": .follow
        default: .other
        }
        return Activity(
            id: id, kind: kind, message: message(text, names: users.map(\.name)),
            date: date(node["timestamp_ms"]), users: users, tweet: tweet,
            url: node["notification_url"]["url"].nonEmptyString
                .flatMap { URL(string: $0, relativeTo: URL(string: "https://twitter.com/"))?.absoluteURL })
    }

    /// Puts a notice into bird language, leaving people's names as they wrote them.
    private static func message(_ text: String, names: [String]) -> String {
        func stand(_ index: Int) -> String { String(Character(Unicode.Scalar(0xE000 + index)!)) }
        let names = Array(names.prefix(20))
        var result = text
        for (index, name) in names.enumerated() where !name.isEmpty {
            result = result.replacingOccurrences(of: name, with: stand(index))
        }
        result = TweetParser.birdLanguage(result)
        for (index, name) in names.enumerated() {
            result = result.replacingOccurrences(of: stand(index), with: name)
        }
        return result
    }

    private static func date(_ value: JSON) -> Date? {
        if let milliseconds = value.double { return Date(timeIntervalSince1970: milliseconds / 1000) }
        guard let text = value.string else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// Unread notifications and messages, from whichever request the site used.
    public static func badges(_ text: String) -> (notifications: Int, messages: Int)? {
        guard let root = JSON(text: text) else { return nil }
        let notifications = root.first("ntab_unread_count")?.int
        let messages = root.first("dm_unread_count")?.int
        guard notifications != nil || messages != nil else { return nil }
        return (notifications ?? 0, messages ?? 0)
    }

    /// What happened to something the user did. Throws the site's own reason if it was refused.
    /// Gives the new tweet's ID where there is one.
    @discardableResult
    public static func outcome(_ response: CapturedResponse) throws(ResponseError) -> String? {
        let root = JSON(text: response.body) ?? JSON(nil)
        let message = root["errors"].array.first?["message"].nonEmptyString
        guard (200..<300).contains(response.status) else {
            throw .message(message.map(TweetParser.birdLanguage) ?? "Twitter refused (\(response.status)).")
        }
        let id = root["data"].first("tweet_results")?["result"]["rest_id"].string
            ?? root["data"].first("tweet_results")?["result"]["tweet"]["rest_id"].string
        // Some successful answers carry warnings as well.
        if let message, id == nil { throw .message(TweetParser.birdLanguage(message)) }
        return id
    }
}

extension FeedItem.Entry {
    /// Whether this is always a row of its own.
    var isStandalone: Bool {
        switch self {
        case .tweet, .unavailable: false
        case .user, .trend, .list, .activity: true
        }
    }
}
