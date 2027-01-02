import Foundation

enum TweetParser {
    static func entry(_ result: JSON, fallbackID: String) -> FeedItem.Entry? {
        if let tweet = tweet(result) { return .tweet(tweet) }
        if let message = unavailableMessage(result) { return .unavailable(id: fallbackID, message: message) }
        return nil
    }

    static func tweet(_ result: JSON, depth: Int = 0) -> Tweet? {
        let node = result["tweet"].exists ? result["tweet"] : result
        let legacy = node["legacy"]
        guard depth < 3,
              let id = node["rest_id"].string ?? legacy["id_str"].string,
              let author = user(node["core"]["user_results"]["result"]),
              legacy.exists || node["details"].exists
        else { return nil }

        let original = legacy["retweeted_status_result"]["result"]
        if original.exists {
            // An original that can't be shown leaves nothing worth a row.
            guard var tweet = tweet(original, depth: depth + 1) else { return nil }
            tweet.retweetedBy = author
            return tweet
        }

        let mediaEntities = [legacy["extended_entities"]["media"], legacy["entities"]["media"], node["media_entities2"]]
            .first(where: \.exists) ?? JSON(nil)
        var hidden = Set(mediaEntities.array.compactMap { $0["url"].string })

        var quote: Quote?
        let quoted = node["quoted_status_result"].exists
            ? node["quoted_status_result"]["result"] : node["quoted_tweet_results"]["result"]
        if let inner = tweet(quoted, depth: depth + 1) {
            quote = .tweet(inner)
        } else if depth == 0, legacy["is_quote_status"].bool {
            quote = .unavailable(unavailableMessage(quoted) ?? "This Tweet is unavailable.")
        }
        if quote != nil, let short = legacy["quoted_status_permalink"]["url"].string { hidden.insert(short) }

        // Long tweets carry their full text separately.
        let note = node["note_tweet"]["note_tweet_results"]["result"]
        var text = note["text"].nonEmptyString ?? legacy["full_text"].string ?? node["details"]["full_text"].string ?? ""
        let entities = note["text"].nonEmptyString != nil ? note["entity_set"] : legacy["entities"]
        if note["text"].nonEmptyString == nil, let start = legacy["display_text_range"].array.first?.int, start > 0 {
            // Drops the automatic "@someone" at the start of replies.
            text = String(String.UnicodeScalarView(text.unicodeScalars.dropFirst(start)))
        }

        let card = node["card"]["legacy"].exists ? node["card"]["legacy"] : node["card"]
        let counts = node["counts"]
        func count(_ key: String) -> Int { legacy[key].int ?? counts[key].int ?? 0 }
        return Tweet(
            id: id,
            author: author,
            text: TextParser.runs(text, entities: entities, hiding: hidden),
            date: date(fromID: id),
            replyingTo: legacy["in_reply_to_screen_name"].nonEmptyString
                ?? node["reply_to_user_results"]["result"]["core"]["screen_name"].nonEmptyString,
            media: mediaEntities.array.compactMap(media),
            card: article(node, author: author) ?? linkCard(card, links: entities["urls"].array),
            poll: poll(card),
            quote: quote,
            replies: count("reply_count"),
            retweets: count("retweet_count"),
            quotes: count("quote_count"),
            likes: count("favorite_count"),
            views: node["views"]["count"].int,
            isLiked: legacy["favorited"].bool,
            isRetweeted: legacy["retweeted"].bool,
            isBookmarked: legacy["bookmarked"].bool,
            note: communityNote(node["birdwatch_pivot"]),
            source: node["source"].string.flatMap(sourceName),
            replyLimit: replyLimit(result, node)
        )
    }

    private static func replyLimit(_ result: JSON, _ node: JSON) -> ReplyLimit? {
        let legacy = node["legacy"]
        let limits = [result["limitedActionResults"], node["limitedActionResults"], result["limited_action_results"], node["limited_action_results"]]
            .first(where: \.exists) ?? JSON(nil)
        let refusal = limits["limited_actions"].array.first { $0["action"].string?.lowercased() == "reply" }
        let excludesViewer = refusal != nil || ["limited_replies", "blocked_viewer"].contains(legacy["limited_actions"].string)

        let control = [legacy["conversation_control"], node["conversation_control"]].first(where: \.exists) ?? JSON(nil)
        let owner = control["conversation_owner_results"]["result"]
        let name = (owner["core"]["screen_name"].nonEmptyString ?? owner["legacy"]["screen_name"].nonEmptyString)
            .map { "@" + $0 } ?? "the author"
        let policy = control["policy"].string ?? node["details"]["conversation_control_details"]["mode"].string
            ?? node["conversation_control_details"]["mode"].string
        let reason: String? = switch policy?.lowercased() {
        case "community", "co": "Only accounts \(name) follows or mentioned can reply."
        case "byinvitation": "Only accounts \(name) mentioned can reply."
        case "verified": "Only verified accounts and accounts \(name) mentioned can reply."
        case "subscribers": "Only subscribers of \(name) and accounts they mentioned can reply."
        case "mynetwork": "Only accounts in the network of \(name) can reply."
        default: nil
        }
        if let reason { return ReplyLimit(excludesViewer: excludesViewer, reason: reason) }
        guard excludesViewer else { return nil }
        let prompt = refusal?["prompt"]["subtext"]["text"].nonEmptyString
        return ReplyLimit(excludesViewer: true, reason: prompt.map(birdLanguage) ?? "Twitter doesn’t let this account reply here.")
    }

    static func user(_ result: JSON) -> User? {
        // The site has been moving everything out of `legacy`; accept either place.
        let legacy = result["legacy"], core = result["core"]
        guard let handle = core["screen_name"].nonEmptyString ?? legacy["screen_name"].nonEmptyString,
              let id = result["rest_id"].string ?? legacy["id_str"].string
        else { return nil }

        let type = result["verification"]["verified_type"].string ?? legacy["verified_type"].string
        let badge: User.Badge? = switch type {
        case "Business": .business
        case "Government": .government
        default:
            result["is_blue_verified"].bool || result["verification"]["is_blue_verified"].bool || legacy["verified"].bool || result["verification"]["verified"].bool
                ? .blue : nil
        }
        func relation(_ key: String) -> Bool {
            result["relationship_perspectives"][key].bool || legacy[key].bool
        }
        let avatar = result["avatar"]["image_url"].string ?? legacy["profile_image_url_https"].string
        let entities = result["profile_bio"]["entities"].exists ? result["profile_bio"]["entities"] : legacy["entities"]
        let bio = result["profile_bio"]["description"].nonEmptyString ?? legacy["description"].string ?? ""

        return User(
            id: id,
            name: TextParser.unescape(core["name"].string ?? legacy["name"].string ?? handle),
            handle: handle,
            avatarURL: avatar.flatMap { URL(string: $0.replacingOccurrences(of: "_normal.", with: "_200x200.")) },
            bannerURL: (result["banner"]["image_url"].url ?? legacy["profile_banner_url"].url).map { $0.appendingPathComponent("1500x500") },
            bio: TextParser.runs(bio, entities: entities["description"]),
            location: result["location"]["location"].nonEmptyString ?? legacy["location"].nonEmptyString,
            website: entities["url"]["urls"].array.first.flatMap(TextParser.link)
                ?? result["website"]["url"].url.map { .link(display: TextParser.birdified($0.host ?? $0.absoluteString), url: $0) },
            joined: joined(core["created_at"].string ?? legacy["created_at"].string),
            followers: legacy["followers_count"].int ?? result["relationship_counts"]["followers"].int,
            following: legacy["friends_count"].int ?? result["relationship_counts"]["following"].int,
            tweetCount: legacy["statuses_count"].int ?? result["tweet_counts"]["tweets"].int,
            badge: badge,
            isProtected: result["privacy"]["protected"].bool || legacy["protected"].bool,
            isFollowed: relation("following"),
            followsYou: relation("followed_by"),
            isMuted: relation("muting"),
            isBlocked: relation("blocking")
        )
    }

    /// Tweet IDs contain their creation time.
    static func date(fromID id: String) -> Date? {
        guard let value = UInt64(id), value > 1 << 32 else { return nil }
        return Date(timeIntervalSince1970: Double((value >> 22) + 1_288_834_974_657) / 1000)
    }

    /// "Tue Mar 21 20:50:14 +0000 2006" becomes "March 2006".
    private static func joined(_ source: String?) -> String? {
        let months = ["Jan": "January", "Feb": "February", "Mar": "March", "Apr": "April", "May": "May",
                      "Jun": "June", "Jul": "July", "Aug": "August", "Sep": "September", "Oct": "October",
                      "Nov": "November", "Dec": "December"]
        guard let parts = source?.split(separator: " "), parts.count == 6,
              let month = months[String(parts[1])] else { return nil }
        return "\(month) \(parts[5])"
    }

    static func unavailableMessage(_ result: JSON) -> String? {
        switch result["__typename"].string {
        case "TweetTombstone":
            let text = result["tombstone"]["text"]["text"].nonEmptyString ?? "This Tweet is unavailable."
            return birdLanguage(text)
        case "TweetUnavailable":
            return "This Tweet is unavailable."
        default:
            return nil
        }
    }

    /// Only for the site's own notices, never for what people wrote.
    static func birdLanguage(_ notice: String) -> String {
        noticeWords.reduce(notice) { $1.0.replacing(in: $0, with: $1.1) }
    }

    private static let noticeWords: [(Pattern, String)] = [
        (Pattern(#"\s*Learn more$"#), ""),
        (Pattern(#"\b[Pp]ost\b"#), "Tweet"),
        (Pattern(#"\b[Pp]osts\b"#), "Tweets"),
        (Pattern(#"\b[Rr]eposted\b"#), "Retweeted"),
        (Pattern(#"\b[Rr]eposts\b"#), "Retweets"),
        (Pattern(#"\b[Rr]epost\b"#), "Retweet"),
        (Pattern(#"\bon X\b"#), "on Twitter"),
    ]

    private static func media(_ node: JSON) -> Media? {
        guard let preview = node["media_url_https"].url else { return nil }
        let size = node["original_info"]
        var ratio = (size["width"].double ?? 16) / max(size["height"].double ?? 9, 1)
        if ratio <= 0 { ratio = 16 / 9 }

        let kind: Media.Kind
        switch node["type"].string {
        case "video", "animated_gif":
            guard let stream = stream(node["video_info"]["variants"].array) else { return nil }
            kind = node["type"].string == "video" ? .video(stream) : .gif(stream)
        default:
            kind = .photo
        }
        return Media(
            id: node["id_str"].string ?? preview.absoluteString,
            kind: kind,
            previewURL: preview,
            aspectRatio: ratio,
            altText: node["ext_alt_text"].nonEmptyString,
            duration: node["video_info"]["duration_millis"].double.map { $0 / 1000 }
        )
    }

    /// Prefers the adaptive stream, then the best MP4.
    private static func stream(_ variants: [JSON]) -> URL? {
        if let adaptive = variants.first(where: { $0["content_type"].string == "application/x-mpegURL" }) {
            return adaptive["url"].url
        }
        return variants
            .filter { $0["content_type"].string == "video/mp4" }
            .max { ($0["bitrate"].int ?? 0) < ($1["bitrate"].int ?? 0) }?["url"].url
    }

    private static func communityNote(_ pivot: JSON) -> [TextRun] {
        let subtitle = pivot["subtitle"]
        guard let text = subtitle["text"].nonEmptyString else { return [] }
        // Links are given as ranges here, over the text as shown.
        let units = Array(text.utf16)
        var runs: [TextRun] = []
        var position = 0
        for entity in subtitle["entities"].array {
            guard let from = entity["fromIndex"].int, let to = entity["toIndex"].int,
                  let url = entity["ref"]["url"].url, from >= position, to > from, to <= units.count else { continue }
            if from > position { runs.append(.text(String(decoding: units[position..<from], as: UTF16.self))) }
            runs.append(.link(display: TextParser.birdified(String(decoding: units[from..<to], as: UTF16.self)), url: url))
            position = to
        }
        if position < units.count { runs.append(.text(String(decoding: units[position...], as: UTF16.self))) }
        return runs
    }

    private static func sourceName(_ html: String) -> String? {
        let name = TextParser.unescape(tag.replacing(in: html, with: "")).trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("X for ") { return "Twitter" + name.dropFirst(1) }
        return name.isEmpty ? nil : name
    }

    private static let tag = Pattern("<[^>]*>")

    private static func article(_ node: JSON, author: User) -> LinkCard? {
        let article = node["article"]["article_results"]["result"]
        guard let title = article["title"].nonEmptyString, let id = node["rest_id"].string,
              let url = URL(string: "https://x.com/\(author.handle)/article/\(id)") else { return nil }
        return LinkCard(
            title: title, summary: article["preview_text"].nonEmptyString, domain: "Article",
            imageURL: article["cover_media"]["media_info"]["original_img_url"].url, url: url)
    }

    private static func bindings(_ card: JSON) -> [String: JSON] {
        var values: [String: JSON] = [:]
        for binding in card["binding_values"].array {
            if let key = binding["key"].string { values[key] = binding["value"] }
        }
        return values
    }

    private static func linkCard(_ card: JSON, links: [JSON]) -> LinkCard? {
        guard let name = card["name"].string, !name.hasPrefix("poll") else { return nil }
        let values = bindings(card)
        guard let title = values["title"]?["string_value"].nonEmptyString else { return nil }
        let short = values["card_url"]?["string_value"].string ?? card["url"].string
        let expanded = links.first { $0["url"].string == short }?["expanded_url"].url
        guard let url = expanded ?? short.flatMap(URL.init(string:)), url.scheme?.hasPrefix("http") == true else { return nil }
        let image = ["photo_image_full_size_large", "summary_photo_image_large", "thumbnail_image_large", "thumbnail_image"]
            .lazy.compactMap { values[$0]?["image_value"]["url"].url }.first
        return LinkCard(
            title: TextParser.unescape(title),
            summary: values["description"]?["string_value"].nonEmptyString.map(TextParser.unescape),
            domain: TextParser.birdified(
                values["vanity_url"]?["string_value"].nonEmptyString
                    ?? values["domain"]?["string_value"].nonEmptyString ?? url.host ?? ""),
            imageURL: image,
            url: url
        )
    }

    private static func poll(_ card: JSON) -> Poll? {
        guard card["name"].string?.hasPrefix("poll") == true else { return nil }
        let values = bindings(card)
        let choices = (1...4).compactMap { number -> Poll.Choice? in
            guard let label = values["choice\(number)_label"]?["string_value"].nonEmptyString else { return nil }
            return .init(label: TextParser.unescape(label), votes: values["choice\(number)_count"]?["string_value"].int ?? 0)
        }
        guard !choices.isEmpty else { return nil }
        return Poll(choices: choices, isFinal: values["counts_are_final"]?["boolean_value"].bool ?? false)
    }
}
