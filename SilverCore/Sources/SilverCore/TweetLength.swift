import Foundation

public enum TweetLength {
    public static let limit = 280

    /// Counts the way Twitter does: links are 23, and Chinese, Japanese, Korean and emoji are 2.
    public static func of(_ text: String) -> Int {
        var total = 0
        var position = text.startIndex
        func add(_ part: Substring) {
            for character in part {
                let scalars = character.unicodeScalars
                if scalars.count > 1, scalars.contains(where: { $0.properties.isEmoji && $0.value > 0xFF || $0.value == 0xFE0F }) {
                    total += 2
                } else {
                    for scalar in scalars {
                        switch scalar.value {
                        case 0...4351, 8192...8205, 8208...8223, 8242...8247: total += 1
                        default: total += 2
                        }
                    }
                }
            }
        }
        for range in links.ranges(in: text) {
            add(text[position..<range.lowerBound])
            total += 23
            position = range.upperBound
        }
        add(text[position...])
        return total
    }

    private static let links = Pattern(#"https?://[^\s]+"#)
}
