import SilverCore
import SwiftUI

/// A navigation stack that also opens links to tweets, profiles and searches inside the app.
struct Navigation<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 16, *) {
            Stack { content }
        } else {
            NavigationView { LegacyScreen { content } }.navigationViewStyle(.stack)
        }
    }
}

@available(iOS 16, *)
private struct Stack<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var path: [Destination] = []

    var body: some View {
        NavigationStack(path: $path) {
            content.navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let destination = Destination(url) else { return .systemAction }
            path.append(destination)
            return .handled
        })
        #if DEBUG
        .task {
            guard Demo.isOn, Demo.takeStart(), let start = Demo.start else { return }
            // As if tapped, once the feed has shown.
            if Demo.isSlow { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            path = [start]
        }
        #endif
    }
}

/// On iOS 15 each screen holds the link to the one after it.
private struct LegacyScreen<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var next: Destination?

    var body: some View {
        content
            .background {
                NavigationLink(isActive: Binding { next != nil } set: { if !$0 { next = nil } }) {
                    if let next {
                        // Erased because screens lead to each other without end.
                        AnyView(LegacyScreen<DestinationView> { DestinationView(destination: next) })
                    }
                } label: {
                    EmptyView()
                }
                .hidden()
            }
            .environment(\.openURL, OpenURLAction { url in
                guard let destination = Destination(url) else { return .systemAction }
                next = destination
                return .handled
            })
            #if DEBUG
            .task {
                guard Demo.isOn, Demo.takeStart(), let start = Demo.start else { return }
                if Demo.isSlow { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                next = start
            }
            #endif
    }
}

private struct DestinationView: View {
    let destination: Destination

    var body: some View {
        switch destination {
        case .thread(let id): ThreadView(id: id)
        case .profile(let handle): ProfileView(handle: handle)
        case .search(let query): SearchResults(query: query).navigationTitle(query)
        case .feed(let source, let title): FeedScreen(source, title: title)
        }
    }
}
