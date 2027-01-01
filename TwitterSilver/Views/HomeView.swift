import SilverCore
import SwiftUI

struct HomeView: View {
    @State private var tab = FeedSource.HomeTab.forYou
    @State private var forYou = FeedSession(.home(.forYou))
    @State private var following = FeedSession(.home(.following))
    @State private var showsSettings = false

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
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsSite = false
    @State private var confirmsLogOut = false

    var body: some View {
        NavigationStack {
            Form {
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
            .toolbar { Button("Done", role: .close) { dismiss() } }
            .sheet(isPresented: $showsSite) {
                BrowserView(title: "Twitter", url: FeedSource.home(.forYou).url)
            }
        }
    }
}
