import SwiftUI
import UIKit

/// The colours Twitter offers for links and buttons.
enum Highlight: String, CaseIterable {
    case blue, yellow, magenta, purple, orange, green

    static let setting = "highlight"

    var color: Color {
        switch self {
        case .blue: .twitterBlue
        case .yellow: Color(red: 255 / 255, green: 173 / 255, blue: 31 / 255)
        case .magenta: Color(red: 224 / 255, green: 36 / 255, blue: 94 / 255)
        case .purple: Color(red: 121 / 255, green: 75 / 255, blue: 196 / 255)
        case .orange: Color(red: 244 / 255, green: 93 / 255, blue: 34 / 255)
        case .green: Color(red: 23 / 255, green: 191 / 255, blue: 99 / 255)
        }
    }
}

extension ShapeStyle where Self == Color {
    static var twitterBlue: Color { Color(red: 29 / 255, green: 161 / 255, blue: 242 / 255) }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func sent() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failed() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
