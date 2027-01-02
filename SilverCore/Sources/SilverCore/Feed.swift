/// What a screen shows, built up page by page.
public struct Feed: Sendable {
    public private(set) var items: [FeedItem] = []
    public private(set) var hasMore = false
    public private(set) var waitsForPress = false
    private var seen: Set<String> = []

    public init() {}

    /// Whether rows were left out because their tweets had been read.
    public private(set) var hidRead = false

    /// Adds a page and returns how many rows were new. Leaves out rows with nothing but `read` tweets.
    @discardableResult
    public mutating func append(_ page: TimelinePage, hiding read: Set<String> = []) -> Int {
        let before = items.count
        for item in page.items {
            if !read.isEmpty, item.entries.allSatisfy({ $0.tweet.map { read.contains($0.id) } ?? false }) {
                hidRead = true
                continue
            }
            // A conversation is shown again only if it brings a tweet we haven't shown.
            let isNew = item.entries.contains { !seen.contains($0.id) }
            guard isNew, !items.contains(where: { $0.id == item.id }) else { continue }
            seen.formUnion(item.entries.map(\.id))
            items.append(item)
        }
        let added = items.count - before
        // A page that says "more" but holds no tweets is how the site marks the end.
        hasMore = page.hasMore && !page.items.isEmpty
        waitsForPress = page.waitsForPress
        return added
    }

    /// For when the site has nothing more, whatever its last page said.
    public mutating func end() { hasMore = false }

    public mutating func replace(with page: TimelinePage, hiding read: Set<String> = []) {
        self = Feed()
        append(page, hiding: read)
    }
}
