import Foundation

/// A forgiving view over parsed JSON. Missing keys and wrong types give `nil`
/// instead of throwing, because the site changes its responses without notice.
struct JSON {
    let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw is NSNull ? nil : raw
    }

    init?(text: String) {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return nil }
        self.init(value)
    }

    subscript(key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }

    var exists: Bool { raw != nil }
    var array: [JSON] { (raw as? [Any])?.map(JSON.init) ?? [] }
    var string: String? { raw as? String }
    var nonEmptyString: String? { string.flatMap { $0.isEmpty ? nil : $0 } }
    var bool: Bool { raw as? Bool ?? false }
    var url: URL? { nonEmptyString.flatMap(URL.init(string:)) }

    /// Counts arrive both as numbers and as strings.
    var int: Int? { (raw as? Int) ?? string.flatMap { Int($0) } }
    var double: Double? { (raw as? Double) ?? int.map(Double.init) }

    /// Breadth-first search for the first value stored under `key`.
    func first(_ key: String, maxDepth: Int = 8) -> JSON? {
        var level = [self]
        for _ in 0..<maxDepth {
            var next: [JSON] = []
            for node in level {
                guard let object = node.raw as? [String: Any] else { continue }
                if node[key].exists { return node[key] }
                next += object.values.map(JSON.init)
            }
            if next.isEmpty { return nil }
            level = next
        }
        return nil
    }
}
