import SwiftUI

struct RootView: View {
    @ObservedObject private var account = Account.shared

    var body: some View {
        ZStack {
            PageContainer()
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Color(.systemBackground).ignoresSafeArea()
            switch state {
            case .checking: Bird(size: 72)
            case .loggedOut: WelcomeView()
            case .loggedIn: MainView()
            }
        }
        .task { await account.start() }
    }

    private var state: Account.State {
        #if DEBUG
        if Demo.isOn { return .loggedIn }
        #endif
        return account.state
    }
}

/// Keeps the browser pages in the window, covered by the app itself.
private struct PageContainer: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { HiddenPagePool.shared.container }
    func updateUIView(_ view: UIView, context: Context) {}
}

struct Bird: View {
    var size: CGFloat

    var body: some View {
        Image("Bird")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(.twitterBlue)
            .accessibilityLabel("Twitter")
    }
}

private struct WelcomeView: View {
    @State private var showsLogin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Bird(size: 44).frame(maxWidth: .infinity)
            Spacer()
            Text("See what’s happening in the world right now.")
                .font(.largeTitle.weight(.heavy))
            Spacer()
            Button { showsLogin = true } label: {
                Text("Log in").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            Text("You log in on Twitter’s own page. Your password goes only to Twitter, and your session stays on this device.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: 500)
        .sheet(isPresented: $showsLogin) { BrowserView(title: "Log in to Twitter", url: Site.login) }
    }
}

private struct MainView: View {
    private enum Tab: String { case home, search, activity, messages }

    @ObservedObject private var badges = Badges.shared
    @ObservedObject private var presenter = Presenter.shared
    @State private var tab: Tab = {
        #if DEBUG
        if let tab = Demo.tab.flatMap(Tab.init) { return tab }
        #endif
        return .home
    }()

    var body: some View {
        TabView(selection: $tab) {
            Navigation { HomeView() }
                .tabItem { Label("Home", systemImage: "house") }.tag(Tab.home)
            Navigation { SearchView() }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(Tab.search)
            Navigation { ActivityView() }
                .tabItem { Label("Notifications", systemImage: "bell") }.tag(Tab.activity)
                .badge(badges.notifications)
            MessagesView(isCurrent: tab == .messages)
                .tabItem { Label("Messages", systemImage: "envelope") }.tag(Tab.messages)
                .badge(badges.messages)
        }
        .minimizesTabBar()
        .sheet(item: $presenter.sheet) { sheet in
            switch sheet {
            case .compose(let draft): ComposeView(draft: draft)
            case .browser(let title, let url): BrowserView(title: title, url: url, closesAfterLogin: false)
            }
        }
        .alert(
            presenter.problem?.title ?? "", isPresented: Binding { presenter.problem != nil } set: { if !$0 { presenter.problem = nil } },
            presenting: presenter.problem
        ) { problem in
            Button("Open on Twitter") { presenter.sheet = .browser(title: "Twitter", url: problem.page) }
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
    }
}

/// What to show over the whole app, set from wherever it's needed.
@MainActor
final class Presenter: ObservableObject {
    static let shared = Presenter()

    enum Sheet: Identifiable {
        case compose(Draft)
        case browser(title: String, url: URL)

        var id: String {
            switch self {
            case .compose(let draft): draft.id.uuidString
            case .browser(_, let url): url.absoluteString
            }
        }
    }

    struct Problem {
        let title: String
        let message: String
        let page: URL
    }

    @Published var sheet: Sheet?
    @Published var problem: Problem?
}
