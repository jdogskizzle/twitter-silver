import Foundation
import SilverCore

/// A picture or video to send with a tweet.
struct Attachment: Identifiable {
    let id = UUID()
    let name: String
    let type: String
    let data: Data
}

/// Does things on Twitter by pressing the site's own buttons in a hidden page: one at a time,
/// and only for something the person tapped.
@MainActor
final class SiteActions: HiddenPageOwner {
    static let shared = SiteActions()

    struct Problem: LocalizedError {
        let errorDescription: String?
        /// Whether it may have gone through all the same.
        var isUncertain = false
        init(_ text: String, isUncertain: Bool = false) {
            errorDescription = text
            self.isUncertain = isUncertain
        }
    }

    private var previous: Task<Void, Never>?
    private var page: HiddenPage?
    private var expected: Set<String> = []
    private var response: CapturedResponse?
    private var trouble: String?

    func set(_ kind: Interactions.Kind, id: String, to isOn: Bool, page url: URL) async throws {
        let operation = switch kind {
        case .like: isOn ? "FavoriteTweet" : "UnfavoriteTweet"
        case .retweet: isOn ? "CreateRetweet" : "DeleteRetweet"
        case .bookmark: isOn ? "CreateBookmark" : "DeleteBookmark"
        case .follow: isOn ? "friendships/create" : "friendships/destroy"
        }
        _ = try await inTurn {
            try await self.run(
                ["kind": kind.rawValue, "id": id, "on": isOn], at: url, expecting: [operation], mustConfirm: false)
        }
    }

    /// Sends a tweet and gives its ID.
    func tweet(_ text: String, replyingTo: String?, quoting: URL?, files: [Attachment]) async throws -> String {
        let url = Self.composer(text, replyingTo: replyingTo, quoting: quoting)
        let files = files.map { ["name": $0.name, "type": $0.type, "data": $0.data.base64EncodedString()] }
        let id = try await inTurn {
            try await self.run(
                ["kind": "tweet", "files": files], at: url, expecting: ["CreateTweet", "CreateNoteTweet"], mustConfirm: true)
        }
        return id ?? ""
    }

    /// The site's own composer, already filled in.
    static func composer(_ text: String, replyingTo: String?, quoting: URL?) -> URL {
        var parts = URLComponents(string: "https://x.com/intent/post")!
        parts.queryItems = [URLQueryItem(name: "text", value: text)]
        if let replyingTo { parts.queryItems?.append(.init(name: "in_reply_to", value: replyingTo)) }
        if let quoting { parts.queryItems?.append(.init(name: "url", value: quoting.absoluteString)) }
        // A bare "+" would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    private func inTurn(_ work: @escaping @MainActor () async throws -> String?) async throws -> String? {
        let before = previous
        let account = Account.shared.currentID
        let task = Task { @MainActor () async throws -> String? in
            await before?.value
            guard account == Account.shared.currentID else { throw Problem("You changed accounts before this was done.") }
            return try await work()
        }
        previous = Task { _ = try? await task.value }
        return try await task.value
    }

    private func run(
        _ request: [String: Any], at url: URL, expecting operations: Set<String>, mustConfirm: Bool
    ) async throws -> String? {
        expected = operations
        response = nil
        trouble = nil
        let page = await HiddenPagePool.shared.borrow(for: self)
        self.page = page
        defer {
            self.page = nil
            HiddenPagePool.shared.giveBack(page)
        }
        if page.isWarm, !mustConfirm {
            await page.navigate(to: url)
        } else {
            page.load(url)
            await wait(20) { !page.webView.isLoading && page.webView.url != nil }
        }
        if let trouble { throw Problem(trouble) }

        let result: String
        do {
            result = try await page.act(request)
        } catch {
            // The page went away while the button was being pressed.
            throw Problem(trouble ?? "The page closed before Twitter answered.", isUncertain: true)
        }
        if result == "missing" {
            throw Problem(trouble ?? "This app couldn’t find the button on Twitter’s site. You can do it there instead.")
        }
        if result == "already" { return nil }
        // "done" without an answer means that the site has a new name for it.
        await wait(mustConfirm ? 30 : 8) { self.response != nil || self.trouble != nil }
        if let response {
            do throws(ResponseError) {
                return try ResponseParser.outcome(response)
            } catch {
                switch error {
                case .message(let message): throw Problem(message)
                case .unreadable: throw Problem("Twitter sent something this app doesn’t understand.")
                }
            }
        }
        if let trouble { throw Problem(trouble, isUncertain: true) }
        if mustConfirm || result != "done" { throw Problem("Twitter didn’t confirm it.", isUncertain: true) }
        return nil
    }

    private func wait(_ seconds: TimeInterval, for condition: () -> Bool) async {
        let deadline = Date() + seconds
        while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 50_000_000) }
    }

    // MARK: HiddenPageOwner

    func page(_ page: HiddenPage, received response: CapturedResponse) {
        guard page === self.page, expected.contains(response.operation) else { return }
        self.response = response
    }

    func page(_ page: HiddenPage, failedWith message: String) {
        if page === self.page { trouble = message }
    }

    func pageNeedsLogin(_ page: HiddenPage) {
        if page === self.page { trouble = "Twitter wants you to log in again." }
    }

    func pageWasTaken(_ page: HiddenPage) {
        if page === self.page { trouble = "The page was closed to free up memory." }
    }
}
