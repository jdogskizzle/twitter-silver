import UIKit
import WebKit

/// Lends out browser pages. Each is a whole copy of the site in memory, so there are only a few,
/// and a page that a closed screen gives back is reused rather than loaded again.
@MainActor
final class HiddenPagePool {
    static let shared = HiddenPagePool()

    /// Pages only run at full speed inside a window, so they sit in this view behind the app.
    let container = UIView()
    private let limit = 4
    private var lent: [HiddenPage] = []
    private var spare: [HiddenPage] = []
    private var blocker: WKContentRuleList?

    func borrow(for owner: any HiddenPageOwner) async -> HiddenPage {
        await prepareBlocker()
        let page: HiddenPage
        if let reused = spare.popLast() {
            page = reused
        } else if lent.count >= limit {
            page = lent.removeFirst()
            page.owner?.pageWasTaken(page)
        } else {
            page = makePage()
        }
        page.owner = owner
        lent.append(page)
        return page
    }

    /// A page with the site running in it, whoever has it.
    var anyWarm: HiddenPage? { lent.last(where: \.isWarm) ?? spare.last(where: \.isWarm) }

    /// Gives a page back without keeping it for reuse.
    func discard(_ page: HiddenPage) {
        lent.removeAll { $0 === page }
        page.owner = nil
        page.webView.removeFromSuperview()
    }

    /// Marks a page as recently used, so that it's the last to be taken.
    func touch(_ page: HiddenPage) {
        guard let index = lent.firstIndex(where: { $0 === page }) else { return }
        lent.append(lent.remove(at: index))
    }

    func giveBack(_ page: HiddenPage) {
        guard let index = lent.firstIndex(where: { $0 === page }) else { return }
        lent.remove(at: index)
        page.owner = nil
        if spare.isEmpty { spare.append(page) } else { page.webView.removeFromSuperview() }
    }

    func removeAll() {
        for page in lent { page.owner?.pageWasTaken(page) }
        for page in lent + spare { page.webView.removeFromSuperview() }
        lent = []
        spare = []
    }

    private func makePage() -> HiddenPage {
        let relay = MessageRelay()
        let configuration = Site.configuration()
        let content = configuration.userContentController
        content.add(relay, name: "silver")
        content.addUserScript(WKUserScript(
            source: Site.script("Bridge"), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let blocker { content.add(blocker) }
        let page = HiddenPage(configuration: configuration, messages: relay)
        page.webView.frame = container.bounds
        page.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(page.webView)
        return page
    }

    /// The app loads pictures and video itself, so the hidden pages shouldn't as well.
    private func prepareBlocker() async {
        guard blocker == nil else { return }
        let rules = #"""
        [{"trigger":{"url-filter":"^https://pbs\\.twimg\\.com/"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^https://video\\.twimg\\.com/"},"action":{"type":"block"}}]
        """#
        blocker = try? await WKContentRuleListStore.default()
            .compileContentRuleList(forIdentifier: "media", encodedContentRuleList: rules)
    }
}
