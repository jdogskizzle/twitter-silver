import SilverCore
import SwiftUI

struct UserRow: View {
    let user: User
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarButton(user: user, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        NameLabel(user: user)
                        HandleLine(user: user)
                    }
                    Spacer(minLength: 8)
                    FollowButton(user: user)
                }
                if !user.bio.isEmpty { RunsText(runs: user.bio, font: .subheadline) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .onTapGesture { openURL(user.url) }
    }
}

struct HandleLine: View {
    let user: User

    var body: some View {
        HStack(spacing: 6) {
            Text("@" + user.handle).foregroundStyle(.secondary).lineLimit(1)
            if user.followsYou {
                Text("Follows you")
                    .font(.caption2)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 4))
                    .fixedSize()
            }
        }
        .font(.subheadline)
    }
}

struct FollowButton: View {
    let user: User
    @ObservedObject private var interactions = Interactions.shared
    @ObservedObject private var account = Account.shared
    @State private var confirms = false

    var body: some View {
        if user.handle.lowercased() != account.handle?.lowercased() {
            if interactions.isFollowing(user) {
                Button("Following") { confirms = true }
                    .buttonStyle(.bordered)
                    .confirmationDialog("Unfollow @\(user.handle)?", isPresented: $confirms, titleVisibility: .visible) {
                        Button("Unfollow", role: .destructive) { interactions.toggleFollow(user) }
                    }
            } else {
                Button(user.followsYou ? "Follow back" : "Follow") { interactions.toggleFollow(user) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

struct TrendRow: View {
    let trend: Trend
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(trend.url) } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let context = trend.context { Text(context).font(.footnote).foregroundStyle(.secondary) }
                Text(trend.name).font(.headline)
                if let detail = trend.detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct ListRow: View {
    let list: TweetList
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(list.url) } label: {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.tint, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(list.name).font(.headline)
                        if list.isPrivate { Image(systemName: "lock.fill").font(.caption).accessibilityLabel("Private") }
                    }
                    if let summary = list.summary { Text(summary).font(.subheadline).lineLimit(2) }
                    Text("\(list.owner.map { "@\($0.handle) · " } ?? "")\(Format.count(list.members)) members")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct ActivityRow: View {
    let activity: Activity
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icon.font(.title2).frame(width: 32)
            VStack(alignment: .leading, spacing: 6) {
                if !activity.users.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(activity.users.prefix(7)) { AvatarButton(user: $0, size: 32) }
                    }
                }
                Text(activity.message)
                if let tweet = activity.tweet, !tweet.plainText.isEmpty {
                    Text(tweet.plainText).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                }
                if let date = activity.date {
                    Text(Format.age(of: date)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .onTapGesture {
            if let tweet = activity.tweet { openURL(tweet: tweet) } else if let url { openURL(url) }
        }
        .accessibilityElement(children: .contain)
    }

    private var url: URL? {
        // The site's own link may lead to a list of everyone involved, which only it can show.
        if let url = activity.url, Destination(url) != nil { return url }
        return activity.users.first?.url
    }

    @ViewBuilder private var icon: some View {
        switch activity.kind {
        case .like: Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("Likes")
        case .retweet: Image(systemName: "arrow.2.squarepath").foregroundStyle(.green).accessibilityLabel("Retweets")
        case .follow: Image(systemName: "person.fill").foregroundStyle(.tint).accessibilityLabel("Followers")
        case .other: Bird(size: 24)
        }
    }
}
