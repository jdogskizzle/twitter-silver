import AVFoundation
import SwiftUI

@main
struct TwitterSilverApp: App {
    init() {
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.twitterBlue)
        }
    }
}

extension ShapeStyle where Self == Color {
    static var twitterBlue: Color { Color(red: 29 / 255, green: 161 / 255, blue: 242 / 255) }
}
