import SilverCore
import SwiftUI
import Translation
import UIKit

// Stand-ins for parts of SwiftUI that are newer than iOS 15.

/// A plain navigation stack, for sheets and covers.
struct SimpleNavigation<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
        }
    }
}

struct ShareButton<Label: View>: View {
    let url: URL
    @ViewBuilder var label: Label

    var body: some View {
        if #available(iOS 16, *) {
            ShareLink(item: url) { label }
        } else {
            Button(action: share) { label }
        }
    }

    private func share() {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // iPads show this as a popover, which has to point at something.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(
            x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}

extension ShareButton where Label == Image {
    init(url: URL) {
        self.init(url: url) { Image(systemName: "square.and.arrow.up") }
    }
}

/// A message in place of content, such as an empty feed.
struct Notice<Icon: View, Actions: View>: View {
    let title: String
    var message: String?
    @ViewBuilder var icon: Icon
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            icon
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold())
            if let message { Text(message).foregroundStyle(.secondary) }
            actions.padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

extension Notice where Actions == EmptyView {
    init(title: String, message: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.init(title: title, message: message, icon: icon) { EmptyView() }
    }
}

extension View {
    /// Shrinks the tab bar while scrolling, where iOS can.
    @ViewBuilder func minimizesTabBar() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Lets a cover be pulled away from the screen under it. Older systems show black there.
    @ViewBuilder func showsWhatIsBehind() -> some View {
        if #available(iOS 16.4, *) { presentationBackground(.clear) } else { self }
    }

    /// Apple's own translation sheet.
    @ViewBuilder func translates(_ text: String, isPresented: Binding<Bool>) -> some View {
        if #available(iOS 17.4, *) {
            translationPresentation(isPresented: isPresented, text: text)
        } else {
            self
        }
    }
}
