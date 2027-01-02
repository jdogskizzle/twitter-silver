import SilverCore
import SilverFixtures
import Testing
import WebKit
@testable import TwitterSilver

@MainActor
private final class Recorder: HiddenPageOwner {
    var responses: [CapturedResponse] = []
    var requests: [CapturedResponse] = []
    func page(_ page: HiddenPage, received response: CapturedResponse) { responses.append(response) }
    func page(_ page: HiddenPage, asked request: CapturedResponse) { requests.append(request) }
    func page(_ page: HiddenPage, failedWith message: String) { Issue.record("\(message)") }
    func pageNeedsLogin(_ page: HiddenPage) {}
    func pageWasTaken(_ page: HiddenPage) {}
}

extension AppTests {
/// Runs the injected script against a stand-in for the site. Nothing here touches the network.
@MainActor
@Suite(.serialized) struct BridgeTests {
    private let recorder = Recorder()

    private func open(_ html: String, at address: String = "https://x.com/home") async throws -> HiddenPage {
        let relay = MessageRelay()
        let configuration = Site.configuration()
        configuration.websiteDataStore = .nonPersistent()
        let content = configuration.userContentController
        content.add(relay, name: "silver")
        // Stands in for the network, so it has to be there before the bridge wraps it.
        content.addUserScript(WKUserScript(
            source: """
            window.fetch = async () => new Response(\(quoted(Fixtures.home)), { status: 200 });
            XMLHttpRequest.prototype.open = function () {};
            XMLHttpRequest.prototype.send = function () {
              Object.defineProperty(this, "responseText", { value: "xhr body" });
              Object.defineProperty(this, "status", { value: 429 });
              this.dispatchEvent(new Event("load"));
            };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(
            source: Site.script("Bridge"), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let page = HiddenPage(configuration: configuration, messages: relay)
        page.owner = recorder
        page.webView.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        HiddenPagePool.shared.container.addSubview(page.webView)
        page.webView.loadHTMLString(html, baseURL: URL(string: address)!)
        try await wait { !page.webView.isLoading }
        return page
    }

    private func quoted(_ text: String) -> String {
        String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<800 where !condition() { try await Task.sleep(nanoseconds: 50_000_000) }
        try #require(condition())
    }

    @Test func copiesFetchWithoutDisturbingTheSite() async throws {
        let page = try await open("""
            <script>
            fetch("/i/api/graphql/abc/HomeTimeline", { method: "POST", body: '{"variables":{"count":20}}' })
              .then((r) => r.json()).then((j) => { document.title = Object.keys(j.data)[0]; });
            fetch("/i/api/graphql/abc/SomethingElse");
            </script>
            """)
        try await wait { !recorder.responses.isEmpty && page.webView.title == "home" }
        #expect(recorder.responses.count == 1)
        let response = try #require(recorder.responses.first)
        #expect(response.operation == "HomeTimeline")
        #expect(response.requestBody == #"{"variables":{"count":20}}"#)
        #expect(try ResponseParser.timeline(response.body).items.count == 7)
        #expect(page.isWarm)
        #expect(recorder.requests.map(\.operation) == ["HomeTimeline"])
    }

    @Test func copiesXHR() async throws {
        let page = try await open("""
            <script>
            const request = new XMLHttpRequest();
            request.open("GET", "https://x.com/i/api/graphql/abc/TweetDetail?variables=%7B%22focalTweetId%22%3A%2242%22%7D");
            request.send();
            </script>
            """)
        try await wait { !recorder.responses.isEmpty }
        let response = try #require(recorder.responses.first)
        #expect(response.status == 429)
        #expect(response.body == "xhr body")
        #expect(recorder.requests.count == 1 && recorder.requests.allSatisfy { FeedSource.thread(id: "42").accepts($0) })
        #expect(FeedSource.thread(id: "42").accepts(response))
        withExtendedLifetime(page) {}
    }

    @Test func ignoresOtherSites() async throws {
        let page = try await open(
            "<script>webkit.messageHandlers.silver.postMessage({kind:'response',operation:'HomeTimeline',url:'u',status:200,body:''})</script>",
            at: "https://example.com/")
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(recorder.responses.isEmpty)
        withExtendedLifetime(page) {}
    }

    @Test func selectsTabsNavigatesAndScrolls() async throws {
        let page = try await open("""
            <meta name="viewport" content="width=device-width">
            <div role="tablist"><a role="tab" aria-selected="true">A</a>
            <a role="tab" aria-selected="false" onclick="window.tab = 'following'">B</a></div>
            <div style="height: 5000px"></div>
            <script>addEventListener("popstate", () => { window.went = location.pathname + location.search; });</script>
            """)
        await page.selectTab(1)
        #expect(try await page.webView.evaluateJavaScript("window.tab") as? String == "following")
        await page.scrollToEnd()
        #expect(try await page.webView.evaluateJavaScript("scrollY > 3000") as? Bool == true)
        await page.navigate(to: FeedSource.search("a b", .latest).url)
        #expect(try await page.webView.evaluateJavaScript("window.went") as? String == "/search?q=a%20b&src=typed_query&f=live")
    }

    @Test func readsDataWrittenIntoThePage() async throws {
        let page = try await open(
            "<script>window.data = {value:\(quoted(Fixtures.thread)), other:\"{}\"};</script>", at: "https://x.com/wren_example/status/42")
        try await wait { !recorder.responses.isEmpty }
        let response = try #require(recorder.responses.first)
        #expect(FeedSource.thread(id: "42").accepts(response))
        #expect(try !ResponseParser.timeline(response.body).items.isEmpty)
        withExtendedLifetime(page) {}
    }

    @Test func pressesTheClassicButtons() async throws {
        let page = try await open("""
            <article><a href="/wren/status/41">1h</a><button data-testid="like">no</button></article>
            <article><a href="/wren/status/42">1h</a>
            <button data-testid="like" onclick="this.dataset.testid = 'unlike'">Like</button>
            <button data-testid="retweet" onclick="menu.hidden = false; menu.dataset.testid = 'retweetConfirm'">Retweet</button></article>
            <button id="menu" hidden onclick="document.querySelector('[data-testid=retweet]').dataset.testid = 'unretweet'">Retweet</button>
            <button data-testid="7-unfollow" onclick="sheet.dataset.testid = 'confirmationSheetConfirm'">Following</button>
            <button id="sheet" onclick="document.querySelector('[data-testid=\\'7-unfollow\\']').dataset.testid = '7-follow'">Unfollow</button>
            """)
        #expect(try await page.act(["kind": "like", "id": "42", "on": true]) == "done")
        #expect(try await page.act(["kind": "like", "id": "42", "on": true]) == "already")
        #expect(try await page.act(["kind": "like", "id": "41", "on": false]) == "already")
        #expect(try await page.act(["kind": "retweet", "id": "42", "on": true]) == "done")
        #expect(try await page.act(["kind": "follow", "id": "7", "on": false]) == "done")
    }

    @Test func pressesTheNewButtonsAndSendsTweets() async throws {
        let page = try await open("""
            <article><a href="/wren/status/42">1h</a>
            <span data-engagement-action="like"><button aria-pressed="false" onclick="this.ariaPressed = 'true'">Like</button></span></article>
            <input type="file" multiple data-testid="fileInput" onchange="got = this.files[0].name + this.files[0].size; note.dataset.testid = 'attachments'; send.disabled = false">
            <div id="note"></div>
            <button id="send" data-testid="tweetButton" disabled onclick="document.title = got">Tweet</button>
            """)
        #expect(try await page.act(["kind": "like", "id": "42", "on": true]) == "done")
        let file = ["name": "a.jpg", "type": "image/jpeg", "data": Data("bird".utf8).base64EncodedString()]
        #expect(try await page.act(["kind": "tweet", "files": [file]]) == "done")
        try await wait { page.webView.title == "a.jpg4" }
    }
}
}
