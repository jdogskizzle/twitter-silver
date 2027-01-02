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
                    HStack {
                        TweetByline(tweet: tweet)
                        Spacer(minLength: 4)
                        TweetMenu(tweet: tweet)
                    }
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
        .onTapGesture { openURL(tweet: tweet) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Tweet") { openURL(tweet: tweet) }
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
                Spacer(minLength: 4)
                TweetMenu(tweet: tweet)
            }
            if let handle = tweet.replyingTo { ReplyingTo(handle: handle) }
            TweetContent(tweet: tweet, font: .title3, isSelectable: true)
            if let date = tweet.date {
                Text(([date.formatted(date: .abbreviated, time: .shortened), tweet.source].compactMap { $0 }).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Divider()
            FlowingCounts(counts: [
                .init(value: tweet.retweets, label: "Retweets", url: page("retweets")),
                .init(value: tweet.quotes, label: "Quote Tweets", url: page("quotes")),
                .init(value: tweet.likes, label: "Likes", url: page("likes")),
                .init(value: tweet.views ?? 0, label: "Views", url: nil),
            ])
            Divider()
            TweetActions(tweet: tweet, showsCounts: false)
            if let limit = tweet.replyLimit, !tweet.isOwn {
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: limit.excludesViewer ? "lock.fill" : "person.2.fill").foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(limit.excludesViewer ? "You can’t reply to this Tweet" : "Who can reply?").bold()
                        Text(limit.reason).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
    }

    private func page(_ name: String) -> URL { tweet.url.appendingPathComponent(name) }
}

private struct FlowingCounts: View {
    struct Count {
        let value: Int
        let label: String
        let url: URL?
    }

    let counts: [Count]
    @Environment(\.openURL) private var openURL

    var body: some View {
        if #available(iOS 16, *) {
            ViewThatFits(in: .horizontal) {
                row(spacing: 16).font(.subheadline)
                row(spacing: 10).font(.footnote)
                scrolling
            }
        } else {
            scrolling
        }
    }

    /// For large text, which doesn't fit on one line.
    private var scrolling: some View {
        ScrollView(.horizontal, showsIndicators: false) { row(spacing: 16).font(.subheadline) }
    }

    private func row(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(counts.filter { $0.value > 0 }, id: \.label, content: label)
        }
        .fixedSize()
    }

    private func label(_ count: Count) -> some View {
        Button { if let url = count.url { openURL(url) } } label: {
            Text("\(Text(Format.count(count.value)).bold()) \(Text(count.label).foregroundColor(.secondary))")
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(count.url != nil)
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
            if !tweet.media.isEmpty { MediaGrid(tweet: tweet) }
            if let poll = tweet.poll { PollView(poll: poll, page: tweet.url) }
            if showsQuote, let quote = tweet.quote {
                QuoteView(quote: quote)
            } else if tweet.media.isEmpty, let card = tweet.card {
                CardView(card: card)
            }
            if !tweet.note.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Readers added context", systemImage: "person.2.fill").font(.subheadline.bold())
                    RunsText(runs: tweet.note, font: .subheadline)
                }
                .padding(12)
                .outlined()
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
            CountryFlag(handle: user.handle)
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

struct TweetActions: View {
    let tweet: Tweet
    var showsCounts = true
    @ObservedObject private var interactions = Interactions.shared
    @ObservedObject private var account = Account.shared
    @State private var asksHowToRetweet = false
    @AppStorage(Highlight.setting) private var highlight = Highlight.blue

    var body: some View {
        let isRetweeted = interactions.isOn(.retweet, tweet)
        let isLiked = interactions.isOn(.like, tweet)
        let isBookmarked = interactions.isOn(.bookmark, tweet)
        HStack(spacing: 0) {
            button("Reply", "bubble.left", count: tweet.replies) {
                Presenter.shared.show(.compose(Draft(replyingTo: tweet)))
            }
            .disabled(!canReply)
            .opacity(canReply ? 1 : 0.35)
            .accessibilityHint(canReply ? "" : tweet.replyLimit?.reason ?? "")
            button(
                isRetweeted ? "Undo Retweet" : "Retweet", "arrow.2.squarepath",
                count: interactions.count(.retweet, tweet), color: isRetweeted ? .green : nil
            ) { asksHowToRetweet = true }
            .confirmationDialog("Retweet", isPresented: $asksHowToRetweet) {
                Button(isRetweeted ? "Undo Retweet" : "Retweet") { interactions.toggle(.retweet, tweet) }
                Button("Quote Tweet") { Presenter.shared.show(.compose(Draft(quoting: tweet))) }
            }
            button(
                isLiked ? "Unlike" : "Like", isLiked ? "heart.fill" : "heart",
                count: interactions.count(.like, tweet), color: isLiked ? .pink : nil
            ) { interactions.toggle(.like, tweet) }
            if showsCounts {
                label("chart.bar", count: tweet.views ?? 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tweet.views ?? 0) Views")
            }
            button(
                isBookmarked ? "Remove bookmark" : "Bookmark", isBookmarked ? "bookmark.fill" : "bookmark",
                color: isBookmarked ? highlight.color : nil
            ) { interactions.toggle(.bookmark, tweet) }
            .frame(maxWidth: showsCounts ? 36 : nil)
            ShareButton(url: tweet.url) { Image(systemName: "square.and.arrow.up").padding(.vertical, 6) }
                .accessibilityLabel("Share Tweet")
        }
        .font(showsCounts ? .footnote : .title3)
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
    }

    /// Grey only where Twitter says so, as it may allow some that this app can't tell.
    private var canReply: Bool { tweet.isOwn || tweet.replyLimit?.excludesViewer != true }

    private func button(
        _ name: String, _ symbol: String, count: Int = 0, color: Color? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            label(symbol, count: count).foregroundStyle(color ?? Color.secondary).contentShape(.rect)
        }
        .accessibilityLabel(name)
        .accessibilityValue(count > 0 ? Format.count(count) : "")
    }

    private func label(_ symbol: String, count: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            if showsCounts, count > 0 { Text(Format.count(count)).monospacedDigit() }
        }
        .lineLimit(1)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: showsCounts ? .leading : .center)
    }
}

private extension Tweet {
    @MainActor var isOwn: Bool { author.handle.lowercased() == Account.shared.handle?.lowercased() }
}

struct TweetMenu: View {
    let tweet: Tweet
    @ObservedObject private var account = Account.shared
    @State private var translates = false

    var body: some View {
        Menu {
            if #available(iOS 17.4, *), !tweet.plainText.isEmpty {
                Button("Translate Tweet", systemImage: "character.bubble") { translates = true }
            }
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = tweet.url }
            Button("Copy text", systemImage: "doc.on.doc") { UIPasteboard.general.string = tweet.plainText }
            if tweet.author.handle.lowercased() == account.handle?.lowercased() {
                Button("Delete, pin or edit…", systemImage: "trash") { open("Your Tweet") }
            } else {
                Button("Mute, block or report…", systemImage: "flag") { open("Tweet") }
            }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(minWidth: 28, minHeight: 20).contentShape(.rect)
        }
        .accessibilityLabel("More")
        .translates(tweet.plainText, isPresented: $translates)
    }

    /// These stay on the site, which asks the right questions for each.
    private func open(_ title: String) {
        Presenter.shared.show(.browser(title: title, url: FeedSource.thread(id: tweet.id).url))
    }
}

/// The flag of the country Twitter says an account is based in.
struct CountryFlag: View {
    let handle: String
    @AppStorage(CountryBook.setting) private var isOn = true
    @State private var country: Country?

    var body: some View {
        // Always has a size, since a view without one wouldn't start its task.
        Text(isOn ? country?.flag ?? "" : "")
            .accessibilityLabel(country.map { "Based in \($0.name)" } ?? "")
            .accessibilityHidden(country == nil || !isOn)
            .task(id: isOn ? handle : nil) {
                country = CountryBook.shared.known(handle)
                if isOn, country == nil { country = await CountryBook.shared.country(of: handle) }
            }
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
            .onTapGesture { openURL(tweet: tweet) }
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
    let page: URL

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
                            .fill(leads ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.quaternary))
                            .frame(width: max(6, space.size.width * share))
                    }
                }
            }
            HStack {
                Text("\(Format.count(poll.totalVotes)) votes\(poll.isFinal ? " · Final results" : "")")
                    .foregroundStyle(.secondary)
                if !poll.isFinal {
                    Button("Vote") { Presenter.shared.show(.browser(title: "Vote", url: page)) }
                }
            }
            .font(.footnote)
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
