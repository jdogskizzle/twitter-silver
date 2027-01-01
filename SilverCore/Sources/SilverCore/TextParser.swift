import Foundation

enum TextParser {
    private static let tokens = Pattern(#"https?://t\.co/\w+|@\w+|[#＃$]\w+"#)
    private static let trailingSpace = Pattern(#"\s+$"#)

    /// Splits tweet text into runs, expanding t.co links.
    ///
    /// Links are matched by their text rather than by the index pairs in the
    /// response: those count code points in the HTML-escaped string and go wrong easily.
    static func runs(_ source: String, entities: JSON, hiding hidden: Set<String> = []) -> [TextRun] {
        var links: [String: JSON] = [:]
        for link in entities["urls"].array {
            if let short = link["url"].string { links[short] = link }
        }
        let mentions = Set(entities["user_mentions"].array.compactMap { $0["screen_name"].string?.lowercased() })
        let tags = Set((entities["hashtags"].array + entities["symbols"].array).compactMap { $0["text"].string?.lowercased() })

        var runs: [TextRun] = []
        func append(text: Substring) {
            guard !text.isEmpty else { return }
            let plain = unescape(String(text))
            if case .text(let previous)? = runs.last {
                runs[runs.count - 1] = .text(previous + plain)
            } else {
                runs.append(.text(plain))
            }
        }

        var position = source.startIndex
        for range in tokens.ranges(in: source) {
            let token = String(source[range])
            var run: TextRun?
            if token.hasPrefix("http") {
                if hidden.contains(token) {
                    append(text: source[position..<range.lowerBound])
                    position = range.upperBound
                    continue
                }
                run = links[token].flatMap(link)
            } else if token.hasPrefix("@") {
                let handle = String(token.dropFirst())
                if mentions.contains(handle.lowercased()) { run = .mention(handle) }
            } else if tags.contains(token.dropFirst().lowercased()) {
                run = .tag(token)
            }
            guard let run else { continue }
            append(text: source[position..<range.lowerBound])
            runs.append(run)
            position = range.upperBound
        }
        append(text: source[position...])
        return trimmed(runs)
    }

    static func link(_ entity: JSON) -> TextRun? {
        guard let url = entity["expanded_url"].url ?? entity["url"].url else { return nil }
        let display = entity["display_url"].nonEmptyString ?? url.absoluteString
        return .link(display: birdified(display), url: url)
    }

    /// Shows links to the site under its proper name.
    static func birdified(_ display: String) -> String {
        for prefix in ["x.com", "www.x.com"] where display == prefix || display.hasPrefix(prefix + "/") {
            return "twitter.com" + display.dropFirst(prefix.count)
        }
        return display
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func trimmed(_ runs: [TextRun]) -> [TextRun] {
        var runs = runs
        while case .text(let text)? = runs.last {
            runs.removeLast()
            let kept = trailingSpace.replacing(in: text, with: "")
            if !kept.isEmpty {
                runs.append(.text(kept))
                break
            }
        }
        return runs
    }
}
