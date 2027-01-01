import SilverCore
import SwiftUI

struct ActivityView: View {
    @State private var tab = FeedSource.ActivityTab.all
    @StateObject private var all = FeedSession(.activity(.all))
    @StateObject private var mentions = FeedSession(.activity(.mentions))

    var body: some View {
        FeedView(session: tab == .all ? all : mentions) {
            Picker("Show", selection: $tab) {
                Text("All").tag(FeedSource.ActivityTab.all)
                Text("Mentions").tag(FeedSource.ActivityTab.mentions)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .id(tab)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // New ones have come in since this was last open.
            if Badges.shared.notifications > 0, all.phase == .loaded { Task { await all.load() } }
            Badges.shared.sawNotifications()
        }
    }
}

/// The site's own messages page: chats are encrypted, and only it can read them.
struct MessagesView: View {
    let isCurrent: Bool
    @State private var wasOpened = false

    var body: some View {
        SimpleNavigation {
            Group {
                if wasOpened, !isDemo {
                    SitePage(url: URL(string: "https://x.com/messages")!)
                } else {
                    Notice(title: "Messages") { Image(systemName: "envelope") }
                }
            }
            .navigationTitle("Messages")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { if isCurrent { wasOpened = true } }
        .onChange(of: isCurrent) { isCurrent in if isCurrent { wasOpened = true } }
    }

    private var isDemo: Bool {
        #if DEBUG
        Demo.isOn
        #else
        false
        #endif
    }
}
