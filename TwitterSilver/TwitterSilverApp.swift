import SwiftUI

@main
struct TwitterSilverApp: App {
    @AppStorage(Highlight.setting) private var highlight = Highlight.blue

    init() {
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
        Sound.turnOff()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(highlight.color)
        }
    }
}
