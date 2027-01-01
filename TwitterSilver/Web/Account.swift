import Observation
import WebKit

/// Whether someone is logged in, judged by the site's own session cookie.
@MainActor @Observable
final class Account: NSObject {
    static let shared = Account()

    enum State { case checking, loggedOut, loggedIn }

    private(set) var state = State.checking
    var handle: String? {
        didSet { UserDefaults.standard.set(handle, forKey: "handle") }
    }

    private override init() {
        super.init()
        handle = UserDefaults.standard.string(forKey: "handle")
    }

    func start() async {
        WKWebsiteDataStore.default().httpCookieStore.add(self)
        await check()
    }

    func check() async {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let hasSession = cookies.contains { $0.name == "auth_token" && Site.isSite($0.domain.trimmingPrefix(".").description) }
        let new: State = hasSession ? .loggedIn : .loggedOut
        if state != new { state = new }
    }

    func logOut() async {
        WebPagePool.shared.removeAll()
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        handle = nil
        await check()
    }
}

extension Account: WKHTTPCookieStoreObserver {
    nonisolated func cookiesDidChange(in store: WKHTTPCookieStore) {
        Task { @MainActor in await check() }
    }
}
