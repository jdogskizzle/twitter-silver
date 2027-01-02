import Combine
import SwiftUI

/// Decides when a bar at the top goes away: after scrolling down a little, until scrolling up a little.
@MainActor
final class HidingBar: ObservableObject {
    @Published private(set) var isHidden = false
    /// Where the current move in the other direction began.
    private var turn: CGFloat?

    /// Takes how far the feed is scrolled from its top.
    func scrolled(to offset: CGFloat) {
        let from = turn ?? offset
        if offset <= 8 {
            turn = offset
            if isHidden { isHidden = false }
        } else if isHidden {
            turn = max(from, offset)
            if max(from, offset) - offset > 24 { show(from: offset) }
        } else {
            turn = min(from, offset)
            if offset - min(from, offset) > 24 {
                isHidden = true
                turn = offset
            }
        }
    }

    /// For when another feed comes up, whose position is its own.
    func show() { show(from: nil) }

    private func show(from offset: CGFloat?) {
        if isHidden { isHidden = false }
        turn = offset
    }
}

extension View {
    /// Reports how far a scroll view has moved from its top. Goes on the scroll view itself.
    @ViewBuilder func onScroll(_ action: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { action($1) }
        } else {
            self
        }
    }

    /// The same for older systems. Goes on what's inside the scroll view.
    @ViewBuilder func onScrollOfContent(_ action: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18, *) { self } else { modifier(ContentPosition(action: action)) }
    }
}

private struct ContentPosition: ViewModifier {
    let action: (CGFloat) -> Void
    @State private var top: CGFloat?

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { space in
                let position = space.frame(in: .global).minY
                Color.clear.onChange(of: position) { [position] new in
                    // The first move starts from the top, and nothing but pulling down goes above it.
                    let top = top ?? position
                    self.top = top
                    action(top - new)
                }
            }
        }
    }
}
