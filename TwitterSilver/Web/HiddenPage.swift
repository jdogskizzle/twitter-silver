import SilverCore
import WebKit

@MainActor
protocol HiddenPageOwner: AnyObject {
    func page(_ page: HiddenPage, received response: CapturedResponse)
    /// The site has sent a request. Given as the response it will have, without a status or body.
    func page(_ page: HiddenPage, asked request: CapturedResponse)
    func page(_ page: HiddenPage, failedWith message: String)
    func pageNeedsLogin(_ page: HiddenPage)
    /// The page is gone: another screen needed it, or iOS ended its process.
    func pageWasTaken(_ page: HiddenPage)
}

extension HiddenPageOwner {
    func page(_ page: HiddenPage, asked request: CapturedResponse) {}
}

/// One off-screen browser page. The site runs in it as normal, and what it fetches is passed on.
@MainActor
final class HiddenPage: NSObject {
    let webView: WKWebView
    weak var owner: (any HiddenPageOwner)?
    /// Whether the site is up, so that moving elsewhere needs no full page load.
    private(set) var isWarm = false
    private let account = Account.shared.currentID
    private var addressObservation: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration, messages: MessageRelay) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        messages.page = self
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        addressObservation = webView.observe(\.url) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.addressChanged() }
        }
    }

    #if DEBUG
    /// Stands in for the site in tests.
    static var stub: ((URL) -> String)?
    #endif

    func load(_ url: URL) {
        isWarm = false
        #if DEBUG
        if let stub = Self.stub {
            webView.loadHTMLString(stub(url), baseURL: url)
            return
        }
        #endif
        webView.load(URLRequest(url: url))
    }

    /// Follows a link the way the site does, without reloading it.
    func navigate(to url: URL) async {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = (parts?.percentEncodedPath ?? "/") + (parts?.percentEncodedQuery.map { "?" + $0 } ?? "")
        _ = try? await webView.callAsyncJavaScript(
            """
            window.scrollTo(0, 0);
            history.pushState({}, "", path);
            dispatchEvent(new PopStateEvent("popstate", { state: history.state }));
            """,
            arguments: ["path": path], contentWorld: .page)
    }

    /// Scrolls to the end, which makes the site fetch its next page.
    func scrollToEnd() async {
        _ = try? await webView.callAsyncJavaScript(
            """
            const end = document.documentElement.scrollHeight;
            window.scrollTo(0, Math.max(0, end - 2 * innerHeight));
            await new Promise((done) => setTimeout(done, 150));
            window.scrollTo(0, end);
            // The video viewer scrolls a part of the page instead.
            for (const pager of document.querySelectorAll("[data-immersive-viewer] *, .snap-y")) {
              if (pager.clientHeight > innerHeight / 2 && pager.scrollHeight > pager.clientHeight + 50
                  && /auto|scroll/.test(getComputedStyle(pager).overflowY)) pager.scrollTop = pager.scrollHeight;
            }
            """,
            contentWorld: .defaultClient)
    }

    /// Presses "Show more replies" at the end of a thread: the one plain button that's alone in its row.
    func pressForMore() async {
        _ = try? await webView.callAsyncJavaScript(
            """
            const rows = [...document.querySelectorAll('main [data-testid="cellInnerDiv"]')].slice(-4).reverse();
            for (const row of rows) {
              const buttons = row.querySelectorAll('button, [role="button"]');
              if (buttons.length !== 1 || row.querySelector("article, a, img, [data-testid]")) continue;
              buttons[0].click();
              return;
            }
            """,
            contentWorld: .defaultClient)
    }

    /// Picks one of the tabs at the top of the page once they exist.
    func selectTab(_ index: Int) async {
        _ = try? await webView.callAsyncJavaScript(
            """
            for (let attempt = 0; attempt < 60; attempt++) {
              const tab = document.querySelector(`[role="tab"][data-pinned-timeline="${["for-you", "following"][index]}"]`)
                ?? document.querySelectorAll('[role="tablist"] [role="tab"]')[index];
              if (tab) {
                if (tab.getAttribute("aria-selected") !== "true") tab.click();
                return;
              }
              await new Promise((done) => setTimeout(done, 250));
            }
            """,
            arguments: ["index": index], contentWorld: .defaultClient)
    }

    /// Presses the site's own buttons, as `Actions.js` describes.
    func act(_ arguments: [String: Any]) async throws -> String {
        let result = try await webView.callAsyncJavaScript(
            Site.script("Actions"), arguments: ["request": arguments], contentWorld: .defaultClient)
        return result as? String ?? "missing"
    }

    /// Asks the site where an account is based. `nil` if the page isn't ready to ask.
    func about(_ handle: String) async -> (status: Int, reset: Double?, body: String)? {
        let result = try? await webView.callAsyncJavaScript(
            "return window.__silverAbout ? await window.__silverAbout(handle) : null;",
            arguments: ["handle": handle], contentWorld: .page)
        guard let result = result as? [String: Any], let status = result["status"] as? Int,
              let body = result["body"] as? String else { return nil }
        return (status, result["reset"] as? Double, body)
    }

    private func addressChanged() {
        guard let path = webView.url?.path else { return }
        if path == "/login" || path.hasPrefix("/i/flow/login") || path.hasPrefix("/account/access") {
            owner?.pageNeedsLogin(self)
        }
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        // A page of an account that was just left may still have something to say.
        guard account == Account.shared.currentID, message.frameInfo.isMainFrame, Site.isSite(message.frameInfo.securityOrigin.host),
              let body = message.body as? [String: Any] else { return }
        switch body["kind"] as? String {
        case "response":
            guard let operation = body["operation"] as? String, let url = body["url"] as? String,
                  let status = body["status"] as? Int, let text = body["body"] as? String else { return }
            isWarm = true
            if operation == "Badges" {
                if let counts = ResponseParser.badges(text) { Badges.shared.update(counts) }
                return
            }
            owner?.page(self, received: CapturedResponse(
                operation: operation, url: url, status: status,
                requestBody: body["requestBody"] as? String, body: text))
        case "request":
            guard let operation = body["operation"] as? String, let url = body["url"] as? String else { return }
            owner?.page(self, asked: CapturedResponse(
                operation: operation, url: url, status: 0, requestBody: body["requestBody"] as? String, body: ""))
        case "viewer":
            if let handle = body["handle"] as? String, Destination.isHandle(handle) {
                Account.shared.note(handle: handle)
            }
        default:
            break
        }
    }
}

extension HiddenPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // The hidden page has no business anywhere but the site itself.
        guard action.targetFrame?.isMainFrame == true else { return .allow }
        return Site.isSite(action.request.url?.host ?? "") ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isWarm = false
        owner?.pageWasTaken(self)
    }

    private func fail(_ error: any Error) {
        let code = (error as NSError).code
        // Replacing one load with another isn't a failure.
        guard code != NSURLErrorCancelled, code != 102 else { return }
        owner?.page(self, failedWith: error.localizedDescription)
    }
}

/// `WKUserContentController` keeps its handlers alive, so it gets this instead of the page.
@MainActor
final class MessageRelay: NSObject, WKScriptMessageHandler {
    weak var page: HiddenPage?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        page?.receive(message)
    }
}
