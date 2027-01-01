import SilverCore
import SwiftUI

struct TweetRow: View {
    let tweet: Tweet
    /// Draws the line that joins this tweet to the next.
    var continues = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let user = tweet.retweetedBy {
                TweetNote(text: "\(user.name) Retweeted", symbol: "arrow.2.squarepath")
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 4) {
                    AvatarButton(user: tweet.author, size: 44)
                    if continues {
                        Rectangle().fill(.quaternary).frame(width: 2).frame(maxHeight: .infinity)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    TweetByline(tweet: tweet)
                    if let handle = tweet.replyingTo { ReplyingTo(handle: handle) }
                    TweetContent(tweet: tweet)
                    TweetActions(tweet: tweet)
                }
                .padding(.bottom, continues ? 12 : 0)
            }
            .padding(.horizontal, 14)
        }
        .padding(.top, 10)
        .padding(.bottom, continues ? 0 : 10)
        .contentShape(.rect)
        .onTapGesture { openURL(tweet.url) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Tweet") { openURL(tweet.url) }
    }
}

struct FocusedTweetView: View {
    let tweet: Tweet
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AvatarButton(user: tweet.author, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    NameLabel(user: tweet.author)
                    Text("@" + tweet.author.handle).foregroundStyle(.secondary)
                }
                .onTapGesture { openURL(tweet.author.url) }
            }
            if let handle = tweet.replyingTo { ReplyingTo(handle: handle) }
            TweetContent(tweet: tweet, font: .title3, isSelectable: true)
            if let date = tweet.date {
                Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
            }
            Divider()
            FlowingCounts(counts: [
                (tweet.retweets, "Retweets"), (tweet.quotes, "Quote Tweets"),
                (tweet.likes, "Likes"), (tweet.views ?? 0, "Views"),
            ])
            Divider()
            HStack {
                Spacer()
                ShareButton(url: tweet.url) { Label("Share Tweet", systemImage: "square.and.arrow.up") }
                Spacer()
            }
        }
        .padding(14)
    }
}

private struct FlowingCounts: View {
    let counts: [(value: Int, label: String)]

    var body: some View {
        let shown = counts.filter { $0.value > 0 }
        if #available(iOS 16, *) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { ForEach(shown, id: \.label, content: label) }
                VStack(alignment: .leading, spacing: 6) { ForEach(shown, id: \.label, content: label) }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) { ForEach(shown, id: \.label, content: label) }
        }
    }

    private func label(_ count: (value: Int, label: String)) -> some View {
        Text("\(Text(Format.count(count.value)).bold()) \(Text(count.label).foregroundColor(.secondary))")
            .font(.subheadline)
            .lineLimit(1)
    }
}

/// Text and everything attached to it.
struct TweetContent: View {
    let tweet: Tweet
    var font = Font.body
    var isSelectable = false
    var showsQuote = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !tweet.text.isEmpty {
                RunsText(runs: tweet.text, font: font, isSelectable: isSelectable)
            }
            if !tweet.media.isEmpty { MediaGrid(media: tweet.media) }
            if let poll = tweet.poll { PollView(poll: poll) }
            if showsQuote, let quote = tweet.quote {
                QuoteView(quote: quote)
            } else if tweet.media.isEmpty, let card = tweet.card {
                CardView(card: card)
            }
        }
    }
}

struct RunsText: View {
    let runs: [TextRun]
    var font = Font.body
    var isSelectable = false

    var body: some View {
        if isSelectable {
            text.textSelection(.enabled)
        } else {
            text
        }
    }

    private var text: some View {
        Text(runs.reduce(into: AttributedString()) { result, run in
            var part = AttributedString(run.display)
            part.link = run.linkURL
            result += part
        })
        .font(font)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct TweetByline: View {
    let tweet: Tweet

    var body: some View {
        HStack(spacing: 4) {
            NameLabel(user: tweet.author).layoutPriority(1)
            Text("@" + tweet.author.handle).foregroundStyle(.secondary).lineLimit(1)
            if let date = tweet.date {
                Text("· " + Format.age(of: date)).foregroundStyle(.secondary).fixedSize()
            }
        }
        .font(.subheadline)
    }
}

struct NameLabel: View {
    let user: User

    var body: some View {
        HStack(spacing: 3) {
            Text(user.name).bold().lineLimit(1)
            if let badge = user.badge {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(badge == .blue ? .twitterBlue : badge == .business ? .yellow : .gray)
                    .accessibilityLabel("Verified")
            }
            if user.isProtected {
                Image(systemName: "lock.fill").accessibilityLabel("Protected")
            }
        }
    }
}

private struct ReplyingTo: View {
    let handle: String

    var body: some View {
        RunsText(runs: [.text("Replying to "), .mention(handle)], font: .subheadline)
            .foregroundStyle(.secondary)
    }
}

/// The small grey line above a tweet.
struct TweetNote: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.bold())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 44)
            .padding(.top, 4)
    }
}

/// Counts only: this version reads Twitter, and doesn't act on it.
private struct TweetActions: View {
    let tweet: Tweet

    var body: some View {
        HStack {
            count(tweet.replies, "bubble.left", "Replies")
            count(tweet.retweets + tweet.quotes, "arrow.2.squarepath", "Retweets")
            count(tweet.likes, "heart", "Likes")
            count(tweet.views ?? 0, "chart.bar", "Views")
            ShareButton(url: tweet.url) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share Tweet")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }

    private func count(_ value: Int, _ symbol: String, _ name: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            if value > 0 { Text(Format.count(value)).monospacedDigit() }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(name)")
    }
}

private struct QuoteView: View {
    let quote: Quote
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch quote {
        case .tweet(let tweet):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Avatar(url: tweet.author.avatarURL, size: 20)
                    TweetByline(tweet: tweet)
                }
                TweetContent(tweet: tweet, font: .subheadline, showsQuote: false)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .outlined()
            .contentShape(.rect)
            .onTapGesture { openURL(tweet.url) }
        case .unavailable(let message):
            UnavailableTweet(message: message)
        }
    }
}

struct UnavailableTweet: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
    }
}

private struct PollView: View {
    let poll: Poll

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(poll.choices.enumerated()), id: \.offset) { _, choice in
                let share = poll.totalVotes > 0 ? Double(choice.votes) / Double(poll.totalVotes) : 0
                let leads = choice.votes == poll.choices.map(\.votes).max() && choice.votes > 0
                HStack {
                    Text(choice.label)
                    Spacer()
                    Text(share, format: .percent.precision(.fractionLength(0)))
                }
                .font(.subheadline.weight(leads ? .bold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(alignment: .leading) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 6)
                            .fill(leads ? AnyShapeStyle(.twitterBlue.opacity(0.3)) : AnyShapeStyle(.quaternary))
                            .frame(width: max(6, space.size.width * share))
                    }
                }
            }
            Text("\(Format.count(poll.totalVotes)) votes\(poll.isFinal ? " · Final results" : "")")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CardView: View {
    let card: LinkCard

    var body: some View {
        Link(destination: card.url) {
            VStack(alignment: .leading, spacing: 0) {
                if let image = card.imageURL {
                    Color.clear.aspectRatio(1.91, contentMode: .fit)
                        .overlay { RemoteImage(url: image) }
                        .clipped()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.domain).foregroundStyle(.secondary)
                    Text(card.title).foregroundStyle(.primary).lineLimit(2)
                    if let summary = card.summary {
                        Text(summary).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .outlined()
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func outlined() -> some View {
        clipShape(.rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary) }
    }
}

extension User {
    var url: URL { URL(string: "https://twitter.com/\(handle)")! }
}

struct AvatarButton: View {
    let user: User
    let size: CGFloat
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(user.url) } label: { Avatar(url: user.avatarURL, size: size) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(user.name)’s profile")
    }
}

struct Avatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        RemoteImage(url: url, placeholder: "person.fill")
            .frame(width: size, height: size)
            .clipShape(.circle)
    }
}
