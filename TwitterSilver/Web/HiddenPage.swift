import SilverCore
import WebKit

@MainActor
protocol HiddenPageOwner: AnyObject {
    func page(_ page: HiddenPage, received response: CapturedResponse)
    func page(_ page: HiddenPage, failedWith message: String)
    func pageNeedsLogin(_ page: HiddenPage)
    /// The page is gone: another screen needed it, or iOS ended its process.
    func pageWasTaken(_ page: HiddenPage)
}

/// One off-screen browser page. The site runs in it as normal, and what it fetches is passed on.
@MainActor
final class HiddenPage: NSObject {
    let webView: WKWebView
    weak var owner: (any HiddenPageOwner)?
    /// Whether the site is up, so that moving elsewhere needs no full page load.
    private(set) var isWarm = false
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

    func load(_ url: URL) {
        isWarm = false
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
            """,
            contentWorld: .defaultClient)
    }

    /// Picks one of the tabs at the top of the page once they exist.
    func selectTab(_ index: Int) async {
        _ = try? await webView.callAsyncJavaScript(
            """
            for (let attempt = 0; attempt < 60; attempt++) {
              const tab = document.querySelectorAll('[role="tablist"] [role="tab"]')[index];
              if (tab) {
                if (tab.getAttribute("aria-selected") !== "true") tab.click();
                return;
              }
              await new Promise((done) => setTimeout(done, 250));
            }
            """,
            arguments: ["index": index], contentWorld: .defaultClient)
    }

    private func addressChanged() {
        guard let path = webView.url?.path else { return }
        if path == "/login" || path.hasPrefix("/i/flow/login") || path.hasPrefix("/account/access") {
            owner?.pageNeedsLogin(self)
        }
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, Site.isSite(message.frameInfo.securityOrigin.host),
              let body = message.body as? [String: Any] else { return }
        switch body["kind"] as? String {
        case "response":
            guard let operation = body["operation"] as? String, let url = body["url"] as? String,
                  let status = body["status"] as? Int, let text = body["body"] as? String else { return }
            isWarm = true
            owner?.page(self, received: CapturedResponse(
                operation: operation, url: url, status: status,
                requestBody: body["requestBody"] as? String, body: text))
        case "viewer":
            if let handle = body["handle"] as? String, Destination.isHandle(handle) {
                Account.shared.handle = handle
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
