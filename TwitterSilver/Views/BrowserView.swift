import SilverCore
import SwiftUI
import WebKit

/// The site itself, for logging in and for anything that needs a person.
struct BrowserView: View {
    let title: String
    let url: URL
    var closesAfterLogin = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SitePage(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done", role: .close) { dismiss() } }
                }
        }
        .interactiveDismissDisabled()
        .onChange(of: Account.shared.state) { _, state in
            if closesAfterLogin, state == .loggedIn { dismiss() }
        }
    }
}

private struct SitePage: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = Site.configuration()
        configuration.userContentController.addUserScript(WKUserScript(
            source: Site.script("Birdify").replacingOccurrences(of: "__BIRD_PATH__", with: Site.birdPath),
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
