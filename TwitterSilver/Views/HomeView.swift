import SilverCore
import SwiftUI

struct HomeView: View {
    @State private var tab = FeedSource.HomeTab.forYou
    @StateObject private var forYou = FeedSession(.home(.forYou))
    @StateObject private var following = FeedSession(.home(.following))
    @State private var showsSettings = false
    @ObservedObject private var account = Account.shared
    @Environment(\.openURL) private var openURL

    /// Both stay in place once opened, so that each keeps its position.
    @State private var opened: Set<FeedSource.HomeTab> = [.forYou]
    @State private var tops: [FeedSource.HomeTab: Int] = [:]
    @ObservedObject private var presenter = Presenter.shared
    @StateObject private var bar = HidingBar()
    @Environment(\.accessibilityVoiceOverEnabled) private var usesVoiceOver

    var body: some View {
        ZStack {
            ForEach(FeedSource.HomeTab.allCases, id: \.self) { each in
                if opened.contains(each) {
                    FeedView(
                        session: each == .forYou ? forYou : following, topSignal: tops[each] ?? 0,
                        onScroll: { if tab == each { bar.scrolled(to: $0) } }
                    ) { EmptyView() }
                        .environment(\.isOnScreen, tab == each)
                        .opacity(tab == each ? 1 : 0)
                        .allowsHitTesting(tab == each)
                        .accessibilityHidden(tab != each)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Timeline", selection: $tab) {
                Text("For you").tag(FeedSource.HomeTab.forYou)
                Text("Following").tag(FeedSource.HomeTab.following)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .frame(height: barHeight)
            .offset(y: hidesBar ? -barHeight : 0)
            .opacity(hidesBar ? 0 : 1)
            .allowsHitTesting(!hidesBar)
            .accessibilityHidden(hidesBar)
            // The space stays, so that the tweets don't jump. Behind the title there's always a background.
            .background { Rectangle().fill(.bar).padding(.bottom, hidesBar ? barHeight : 0).ignoresSafeArea(edges: .top) }
            .animation(.easeOut(duration: 0.2), value: hidesBar)
        }
        .onChange(of: tab) {
            opened.insert($0)
            bar.show()
        }
        .onChange(of: presenter.homeTaps) { _ in toTop() }
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button(action: toTop) { Bird(size: 28) }.buttonStyle(.plain).accessibilityLabel("Back to top")
            }
            ToolbarItem(placement: .topBarLeading) { menu }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tweet", systemImage: "square.and.pencil") { Presenter.shared.show(.compose(Draft())) }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    private let barHeight: CGFloat = 48
    private var hidesBar: Bool { bar.isHidden && !usesVoiceOver }

    private var menu: some View {
        Menu {
            if let handle = account.handle {
                Button("Profile", systemImage: "person") { go(handle) }
                Button("Lists", systemImage: "list.bullet.rectangle") { go("\(handle)/lists") }
            }
            Button("Bookmarks", systemImage: "bookmark") { go("i/bookmarks") }
            if let handle = account.handle {
                Button("Communities", systemImage: "person.2") {
                    Presenter.shared.show(.browser(title: "Communities", url: URL(string: "https://x.com/\(handle)/communities")!))
                }
            }
            Divider()
            if account.slots.count > 1 {
                ForEach(Array(account.slots.enumerated()), id: \.element.id) { index, slot in
                    let name = slot.handle.map { "@" + $0 } ?? "Account \(index + 1)"
                    Button { Task { await account.use(slot.id) } } label: {
                        if slot.id == account.currentID { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
            if Account.canAdd {
                Button("Add account", systemImage: "person.badge.plus") { Task { await account.add() } }
            }
            Divider()
            Button("Settings", systemImage: "gearshape") { showsSettings = true }
        } label: {
            Label("Menu", systemImage: "person.crop.circle")
        }
    }

    private func toTop() { tops[tab, default: 0] += 1 }

    private func go(_ path: String) { openURL(URL(string: "https://twitter.com/\(path)")!) }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsSite = false
    @State private var confirmsLogOut = false
    @AppStorage(CountryBook.setting) private var showsFlags = true
    @AppStorage(Highlight.setting) private var highlight = Highlight.blue
    @AppStorage(NextVideos.setting) private var nextVideos = NextVideos.timeline
    @AppStorage(ReadTweets.setting) private var hidesRead = true
    @AppStorage(VideoLoops.inFeed) private var loopsInFeed = false
    @AppStorage(VideoLoops.inFullScreen) private var loopsInFullScreen = false
    @ObservedObject private var filter = RegionFilter.shared

    var body: some View {
        SimpleNavigation {
            Form {
                Section("Highlight color") {
                    HStack {
                        ForEach(Highlight.allCases, id: \.self) { each in
                            Button { highlight = each } label: {
                                Circle().fill(each.color).frame(width: 34, height: 34)
                                    .overlay {
                                        if each == highlight { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) }
                                    }
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(each.rawValue.capitalized)
                            .accessibilityAddTraits(each == highlight ? .isSelected : [])
                        }
                    }
                }
                Section {
                    NavigationLink { RegionsView() } label: {
                        HStack {
                            Text("Blocked regions")
                            Spacer()
                            Text(filter.blocked.isEmpty ? "None" : "\(filter.blocked.count)").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Toggle("Hide Tweets you’ve seen", isOn: $hidesRead)
                } footer: {
                    Text("Leaves them out when you refresh For you. Following always shows everything.")
                }
                Section("Videos") {
                    Toggle("Loop in the timeline", isOn: $loopsInFeed)
                    Toggle("Loop in full screen", isOn: $loopsInFullScreen)
                }
                Section {
                    Picker("Next video", selection: $nextVideos) {
                        Text("From the timeline").tag(NextVideos.timeline)
                        Text("Picked by Twitter").tag(NextVideos.twitter)
                    }
                } footer: {
                    Text("What swiping up in a full screen video goes to: the next one in the timeline you came from, or what Twitter’s own video viewer plays next.")
                }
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
                    Button(Account.shared.handle.map { "Log out @\($0)" } ?? "Log out", role: .destructive) { confirmsLogOut = true }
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

private struct RegionsView: View {
    @ObservedObject private var filter = RegionFilter.shared
    @State private var search = ""

    var body: some View {
        List {
            Section {
                Toggle("Cover Tweets until checked", isOn: $filter.waits)
            } footer: {
                Text("Hides Tweets, Retweets and quotes by accounts Twitter says are based in the places you pick, on Home, search, threads and lists. Twitter limits how fast the app can check accounts, so some can show before they’re checked unless you cover them. An account can choose to show a wider region, such as South Asia, so you may want to pick that too.")
            }
            let chosen = (Country.regions + Country.countries).filter { filter.blocked.contains($0.id) }
            if !chosen.isEmpty, search.isEmpty { Section("Blocked") { rows(chosen) } }
            Section("Regions") { rows(matching(Country.regions)) }
            Section("Countries") { rows(matching(Country.countries)) }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search countries")
        .navigationTitle("Blocked regions")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func matching(_ places: [Country]) -> [Country] {
        search.isEmpty ? places : places.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private func rows(_ places: [Country]) -> some View {
        ForEach(places, id: \.id) { place in
            let isBlocked = filter.blocked.contains(place.id)
            Button {
                if isBlocked { filter.blocked.remove(place.id) } else { filter.blocked.insert(place.id) }
            } label: {
                HStack {
                    Text("\(place.flag) \(place.name)").foregroundColor(.primary)
                    Spacer()
                    if isBlocked { Image(systemName: "checkmark") }
                }
            }
            .accessibilityAddTraits(isBlocked ? .isSelected : [])
        }
    }
}
