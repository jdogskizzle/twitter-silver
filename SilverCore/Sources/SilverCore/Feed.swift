/// What a screen shows, built up page by page.
public struct Feed: Sendable {
    public private(set) var items: [FeedItem] = []
    public private(set) var hasMore = false
    public private(set) var waitsForPress = false
    private var seen: Set<String> = []

    public init() {}

    /// Adds a page and returns how many rows were new.
    @discardableResult
    public mutating func append(_ page: TimelinePage) -> Int {
        let before = items.count
        for item in page.items {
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

    public mutating func replace(with page: TimelinePage) {
        self = Feed()
        append(page)
    }
}
