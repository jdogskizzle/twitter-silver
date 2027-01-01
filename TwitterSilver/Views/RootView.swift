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
    @ObservedObject private var account = Account.shared

    var body: some View {
        TabView {
            Navigation { HomeView() }.tabItem { Label("Home", systemImage: "house") }
            Navigation { SearchView() }.tabItem { Label("Search", systemImage: "magnifyingglass") }
            if let handle {
                Navigation { ProfileView(handle: handle) }.id(handle).tabItem { Label("Profile", systemImage: "person") }
            }
        }
        .minimizesTabBar()
    }

    private var handle: String? {
        #if DEBUG
        if Demo.isOn { return Demo.profile?.handle }
        #endif
        return account.handle
    }
}
