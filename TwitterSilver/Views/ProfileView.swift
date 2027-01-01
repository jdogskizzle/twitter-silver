import SilverCore
import SwiftUI

struct ProfileView: View {
    let handle: String
    @Environment(\.openURL) private var openURL
    @State private var tab = FeedSource.ProfileTab.tweets
    @StateObject private var tweets: FeedSession
    @StateObject private var replies: FeedSession
    @StateObject private var media: FeedSession
    @StateObject private var likes: FeedSession
    @ObservedObject private var account = Account.shared

    init(handle: String) {
        self.handle = handle
        _tweets = StateObject(wrappedValue: FeedSession(.profile(handle: handle, .tweets)))
        _replies = StateObject(wrappedValue: FeedSession(.profile(handle: handle, .replies)))
        _media = StateObject(wrappedValue: FeedSession(.profile(handle: handle, .media)))
        _likes = StateObject(wrappedValue: FeedSession(.profile(handle: handle, .likes)))
    }

    var body: some View {
        FeedView(session: session) {
            if let user { ProfileHeader(user: user) }
            Picker("Show", selection: $tab) {
                Text("Tweets").tag(FeedSource.ProfileTab.tweets)
                Text("Replies").tag(FeedSource.ProfileTab.replies)
                Text("Media").tag(FeedSource.ProfileTab.media)
                // Other people's likes are private.
                if isOwn { Text("Likes").tag(FeedSource.ProfileTab.likes) }
            }
            .pickerStyle(.segmented)
            .padding()
        }
        .id(tab)
        .navigationTitle(user?.name ?? "@" + handle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(isOwn ? "Tweet" : "Tweet to @\(handle)", systemImage: "square.and.pencil") {
                        Presenter.shared.show(.compose(Draft(text: isOwn ? "" : "@\(handle) ")))
                    }
                    ShareButton(url: address) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button("Lists", systemImage: "list.bullet.rectangle") { openURL(address.appendingPathComponent("lists")) }
                    Button(isOwn ? "Edit profile…" : "Message, mute, block or report…", systemImage: isOwn ? "pencil" : "flag") {
                        Presenter.shared.show(.browser(
                            title: "@" + handle, url: FeedSource.profile(handle: handle, .tweets).url))
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    private var address: URL { URL(string: "https://twitter.com/\(handle)")! }
    private var isOwn: Bool { account.handle?.lowercased() == handle.lowercased() }

    /// Whichever tab loaded first supplies the header for all of them.
    private var user: User? { session.profile ?? tweets.profile ?? replies.profile ?? media.profile ?? likes.profile }

    private var session: FeedSession {
        switch tab {
        case .tweets: tweets
        case .replies: replies
        case .media: media
        case .likes: likes
        }
    }
}

private struct ProfileHeader: View {
    let user: User
    @Environment(\.openURL) private var openURL
    @AppStorage(CountryBook.setting) private var showsFlags = true
    @State private var country: Country?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(3, contentMode: .fit)
                .overlay {
                    if let banner = user.bannerURL { RemoteImage(url: banner) } else { Rectangle().fill(.tint) }
                }
                .clipped()
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Avatar(url: user.avatarURL, size: 84)
                        .padding(4)
                        .background(Color(.systemBackground), in: .circle)
                        .padding(.top, -54)
                    Spacer()
                    FollowButton(user: user)
                }
                VStack(alignment: .leading, spacing: 2) {
                    NameLabel(user: user).font(.title2)
                    HandleLine(user: user)
                }
                if !user.bio.isEmpty { RunsText(runs: user.bio) }
                VStack(alignment: .leading, spacing: 4) {
                    if let location = user.location { Label(location, systemImage: "mappin.and.ellipse") }
                    if let website = user.website, let url = website.linkURL {
                        Link(destination: url) { Label(website.display, systemImage: "link") }
                    }
                    if let country {
                        Label(
                            "Account based in \(country.name)\(country.isCertain ? "" : " (may be a VPN)")", systemImage: "globe")
                    }
                    if let joined = user.joined { Label("Joined \(joined)", systemImage: "calendar") }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    count(user.following, "Following", "following")
                    count(user.followers, "Followers", "followers")
                }
            }
            .padding(.horizontal)
        }
        .task(id: showsFlags) { country = showsFlags ? await CountryBook.shared.country(of: user.handle) : nil }
    }

    @ViewBuilder private func count(_ value: Int?, _ label: String, _ path: String) -> some View {
        if let value {
            Button { openURL(user.url.appendingPathComponent(path)) } label: {
                Text("\(Text(Format.count(value)).bold()) \(Text(label).foregroundColor(.secondary))").font(.subheadline)
            }
            .buttonStyle(.plain)
        }
    }
}
