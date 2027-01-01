import SilverCore
import SwiftUI

struct ProfileView: View {
    let handle: String
    @State private var tab = FeedSource.ProfileTab.tweets
    @State private var sessions: [FeedSource.ProfileTab: FeedSession]

    init(handle: String) {
        self.handle = handle
        _sessions = State(initialValue: Dictionary(uniqueKeysWithValues: FeedSource.ProfileTab.allCases.map {
            ($0, FeedSession(.profile(handle: handle, $0)))
        }))
    }

    var body: some View {
        FeedView(session: sessions[tab]!) {
            if let user { ProfileHeader(user: user) }
            Picker("Show", selection: $tab) {
                Text("Tweets").tag(FeedSource.ProfileTab.tweets)
                Text("Tweets & replies").tag(FeedSource.ProfileTab.replies)
                Text("Media").tag(FeedSource.ProfileTab.media)
            }
            .pickerStyle(.segmented)
            .padding()
        }
        .id(tab)
        .navigationTitle(user?.name ?? "@" + handle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: URL(string: "https://twitter.com/\(handle)")!)
            }
        }
    }

    /// Whichever tab loaded first supplies the header for all three.
    private var user: User? { sessions[tab]?.profile ?? sessions.values.lazy.compactMap(\.profile).first }
}

private struct ProfileHeader: View {
    let user: User

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(3, contentMode: .fit)
                .overlay {
                    if let banner = user.bannerURL { RemoteImage(url: banner) } else { Color.twitterBlue }
                }
                .clipped()
            VStack(alignment: .leading, spacing: 10) {
                Avatar(url: user.avatarURL, size: 84)
                    .padding(4)
                    .background(Color(.systemBackground), in: .circle)
                    .padding(.top, -54)
                VStack(alignment: .leading, spacing: 2) {
                    NameLabel(user: user).font(.title2)
                    Text("@" + user.handle).foregroundStyle(.secondary)
                }
                if !user.bio.isEmpty { RunsText(runs: user.bio) }
                VStack(alignment: .leading, spacing: 4) {
                    if let location = user.location { Label(location, systemImage: "mappin.and.ellipse") }
                    if let website = user.website, let url = website.linkURL {
                        Link(destination: url) { Label(website.display, systemImage: "link") }
                    }
                    if let joined = user.joined { Label("Joined \(joined)", systemImage: "calendar") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    count(user.following, "Following")
                    count(user.followers, "Followers")
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder private func count(_ value: Int?, _ label: String) -> some View {
        if let value {
            Text("\(Text(Format.count(value)).bold()) \(Text(label).foregroundStyle(.secondary))").font(.subheadline)
        }
    }
}
