import WebKit

enum Site {
    static let login = URL(string: "https://x.com/i/flow/login")!

    static func isSite(_ host: String) -> Bool {
        ["x.com", "twitter.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The bird from `bird.svg`, as SVG path data.
    static let birdPath = "M96 27 L84 31 C82 20 73 13 62 14 C50 15 42 24 43 36 C28 35 17 28 8 17 C4 28 7 38 15 44 C12 44 9 43 7 42 C8 52 14 59 23 62 C20 63 17 63 15 62 C18 70 25 74 33 75 C25 81 15 84 4 83 C17 91 32 92 46 89 C69 84 84 65 84 42 C89 38 93 33 96 27 Z"

    @MainActor
    static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Account.shared.store
        // Web views leave this part out, and the site then treats them as an unsupported browser.
        configuration.applicationNameForUserAgent = "Version/\(UIDevice.current.systemVersion) Mobile/15E148 Safari/604.1"
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        return configuration
    }

    static func script(_ name: String) -> String {
        let url = Bundle.main.url(forResource: name, withExtension: "js")!
        return try! String(contentsOf: url, encoding: .utf8)
    }
}
