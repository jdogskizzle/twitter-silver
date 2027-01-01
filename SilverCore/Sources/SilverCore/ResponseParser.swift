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
            switch instruction["type"].string {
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
        let result = root["data"]["user"]["result"]
        if let user = TweetParser.user(result) { return user }
        if result["__typename"].string == "UserUnavailable" {
            throw .message(result["reason"].string == "Suspended" ? "Account suspended" : "This account is unavailable")
        }
        if let message = root["errors"].array.first?["message"].nonEmptyString { throw .message(message) }
        guard root["data"].exists else { throw .unreadable }
        throw .message("This account doesn’t exist")
    }

    private static func add(_ entry: JSON, to page: inout TimelinePage, pinned: Bool = false) {
        let content = entry["content"]
        let entryID = entry["entryId"].string ?? ""

        if let cursor = content["cursorType"].string ?? content["itemContent"]["cursorType"].string {
            if ["Bottom", "ShowMoreThreads"].contains(cursor) { page.hasMore = true }
            return
        }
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
        if separately {
            page.items += entries.map { FeedItem(entries: [$0]) }
        } else if !entries.isEmpty {
            page.items.append(FeedItem(entries: entries))
        }
    }

    private static func parse(_ content: JSON, id: String, page: inout TimelinePage) -> FeedItem.Entry? {
        guard content["tweet_results"].exists else { return nil }
        if content["promotedMetadata"].exists || id.hasPrefix("promoted") {
            page.adsRemoved += 1
            return nil
        }
        return TweetParser.entry(content["tweet_results"]["result"], fallbackID: id)
    }
}
