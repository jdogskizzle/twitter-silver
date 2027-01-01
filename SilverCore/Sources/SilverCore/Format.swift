import Foundation

public enum Format {
    /// 950, 1.2K, 15K, 3.4M
    public static func count(_ value: Int) -> String {
        func short(_ unit: Int, _ suffix: String) -> String {
            let tenths = value / (unit / 10)
            return tenths < 100 && tenths % 10 != 0 ? "\(tenths / 10).\(tenths % 10)\(suffix)" : "\(tenths / 10)\(suffix)"
        }
        switch value {
        case ..<1_000: return "\(value)"
        case ..<1_000_000: return short(1_000, "K")
        case ..<1_000_000_000: return short(1_000_000, "M")
        default: return short(1_000_000_000, "B")
        }
    }

    /// 0:42, 12:05, 1:02:03
    public static func duration(_ value: TimeInterval) -> String {
        let seconds = max(0, Int(value.rounded()))
        let tail = String(format: "%02d", seconds % 60)
        guard seconds >= 3_600 else { return "\(seconds / 60):\(tail)" }
        return "\(seconds / 3_600):" + String(format: "%02d", seconds / 60 % 60) + ":\(tail)"
    }

    /// 12s, 5m, 3h, 2d, then a date.
    public static func age(of date: Date, now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<60: return "\(seconds)s"
        case ..<3_600: return "\(seconds / 60)m"
        case ..<86_400: return "\(seconds / 3_600)h"
        case ..<604_800: return "\(seconds / 86_400)d"
        default:
            let calendar = Calendar.current
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            // Short, as it shares a line with the name.
            return date.formatted(sameYear
                ? .dateTime.month(.abbreviated).day() : .dateTime.month(.defaultDigits).day().year(.twoDigits))
        }
    }
}
