import SilverCore
import SwiftUI

struct HomeView: View {
    @State private var tab = FeedSource.HomeTab.forYou
    @StateObject private var forYou = FeedSession(.home(.forYou))
    @StateObject private var following = FeedSession(.home(.following))
    @State private var showsSettings = false
    @ObservedObject private var account = Account.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        FeedView(session: tab == .forYou ? forYou : following) {
            Picker("Timeline", selection: $tab) {
                Text("For you").tag(FeedSource.HomeTab.forYou)
                Text("Following").tag(FeedSource.HomeTab.following)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .id(tab)
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Bird(size: 28) }
            ToolbarItem(placement: .topBarLeading) { menu }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tweet", systemImage: "square.and.pencil") { Presenter.shared.sheet = .compose(Draft()) }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    private var menu: some View {
        Menu {
            if let handle = account.handle {
                Button("Profile", systemImage: "person") { go(handle) }
                Button("Lists", systemImage: "list.bullet.rectangle") { go("\(handle)/lists") }
            }
            Button("Bookmarks", systemImage: "bookmark") { go("i/bookmarks") }
            if let handle = account.handle {
                Button("Communities", systemImage: "person.2") {
                    Presenter.shared.sheet = .browser(title: "Communities", url: URL(string: "https://x.com/\(handle)/communities")!)
                }
            }
            Divider()
            Button("Settings", systemImage: "gearshape") { showsSettings = true }
        } label: {
            Label("Menu", systemImage: "person.crop.circle")
        }
    }

    private func go(_ path: String) { openURL(URL(string: "https://twitter.com/\(path)")!) }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsSite = false
    @State private var confirmsLogOut = false
    @AppStorage(CountryBook.setting) private var showsFlags = true

    var body: some View {
        SimpleNavigation {
            Form {
                Section {
                    Toggle("Show country flags", isOn: $showsFlags)
                } footer: {
                    Text("The country Twitter says each account is based in. The app asks Twitter about each new account you see, up to Twitter’s limit, so flags can take a while to appear.")
                }
                Section {
                    Button("Open Twitter in browser view") { showsSite = true }
                } footer: {
                    Text("Use this if Twitter wants you to confirm something, or for anything this app can’t do yet.")
                }
                Section {
                    Button("Log out", role: .destructive) { confirmsLogOut = true }
                        .confirmationDialog("Log out of Twitter?", isPresented: $confirmsLogOut) {
                            Button("Log out", role: .destructive) {
                                Task { await Account.shared.logOut() }
                                dismiss()
                            }
                        }
                } footer: {
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showsSite) {
                BrowserView(title: "Twitter", url: FeedSource.home(.forYou).url)
            }
        }
    }
}
