import SilverCore
import SwiftUI

/// A navigation stack that also opens links to tweets, profiles and searches inside the app.
struct Navigation<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var path: [Destination] = []

    var body: some View {
        NavigationStack(path: $path) {
            content.navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .thread(let id): ThreadView(id: id)
                case .profile(let handle): ProfileView(handle: handle)
                case .search(let query): SearchResults(query: query).navigationTitle(query)
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let destination = Destination(url) else { return .systemAction }
            path.append(destination)
            return .handled
        })
        #if DEBUG
        .onAppear { if Demo.isOn, path.isEmpty, let start = Demo.start { path = [start] } }
        #endif
    }
}
