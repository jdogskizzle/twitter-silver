import AVFoundation
import Combine
import SilverCore
import SwiftUI

/// Sound other apps are playing goes on until the person turns a video's sound on.
@MainActor
enum Sound {
    static func turnOn() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    static func turnOff() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
    }
}

private struct FeedSessionKey: EnvironmentKey {
    static let defaultValue: FeedSession? = nil
}

private struct IsOnScreenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// The feed a tweet is shown in, which supplies the videos after its own.
    var feedSession: FeedSession? {
        get { self[FeedSessionKey.self] }
        set { self[FeedSessionKey.self] = newValue }
    }
    /// False for a feed that's kept ready behind another.
    var isOnScreen: Bool {
        get { self[IsOnScreenKey.self] }
        set { self[IsOnScreenKey.self] = newValue }
    }
}

// MARK: Playing

/// Plays one video over and over. Sound is always off to begin with.
@MainActor
final class Playback: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var time = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var isPlaying = false
    @Published var isMuted = true {
        didSet {
            guard isMuted != oldValue else { return }
            player?.isMuted = isMuted
            if isMuted { Sound.turnOff() } else { Sound.turnOn() }
        }
    }
    private var events: [AnyCancellable] = []

    func play(_ url: URL, from start: Double = 0) {
        if player == nil {
            let item = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: item)
            player.isMuted = isMuted
            player.actionAtItemEnd = .none
            if start > 0 { player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
            events = [
                Timer.publish(every: 0.25, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.tick() },
                NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in self?.seek(to: 0) },
                // iOS stops videos when the app is put away.
                NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in if let self, isPlaying { self.player?.play() } },
            ]
            self.player = player
        }
        isPlaying = true
        player?.play()
    }

    func pause() {
        isPlaying = false
        player?.pause()
    }

    func seek(to seconds: Double) {
        time = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        pause()
        isMuted = true
        events = []
        player = nil
    }

    private func tick() {
        if let now = player?.currentTime().seconds, now.isFinite, now != time { time = now }
        if let length = player?.currentItem?.duration.seconds, length.isFinite, length != duration { duration = length }
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let gravity: AVLayerVideoGravity

    final class Surface: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.playerLayer.videoGravity = gravity
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

// MARK: In the feed

/// Chooses the one video in the feed that plays: the most central of those in view.
@MainActor
final class VideoStage: ObservableObject {
    static let shared = VideoStage()

    @Published private(set) var current: UUID?
    /// The address of the video whose sound is on.
    @Published var audible: URL?
    /// While a video is open full screen.
    var isSuspended = false { didSet { choose() } }
    /// Where each video was left, so that full screen goes on from there.
    private(set) var positions: [URL: Double] = [:]
    private var distances: [UUID: CGFloat] = [:]

    func report(_ id: UUID, at frame: CGRect, in height: CGFloat) {
        let visible = min(frame.maxY, height) - max(frame.minY, 0)
        distances[id] = frame.height > 0 && visible > frame.height * 0.6 ? abs(frame.midY - height / 2) : nil
        choose()
    }

    func leave(_ id: UUID) {
        distances[id] = nil
        choose()
    }

    func remember(_ url: URL, at seconds: Double) { positions[url] = seconds }

    private func choose() {
        let best = isSuspended ? nil : distances.min { $0.value < $1.value }?.key
        guard best != current else { return }
        current = best
        audible = nil
    }
}

struct InlineVideo: View {
    let media: Media
    @State private var id = UUID()
    @StateObject private var playback = Playback()
    @ObservedObject private var stage = VideoStage.shared
    @Environment(\.isOnScreen) private var isOnScreen

    private var url: URL? {
        switch media.kind {
        case .photo: nil
        case .video(let url), .gif(let url): url
        }
    }

    var body: some View {
        ZStack {
            if let player = playback.player {
                PlayerSurface(player: player, gravity: .resizeAspectFill)
            } else {
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(.tint, in: .circle)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            if case .video = media.kind, let length = media.duration ?? (playback.duration > 0 ? playback.duration : nil) {
                Text(Format.duration(max(0, length - playback.time)))
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: .rect(cornerRadius: 4))
                    .padding(8)
            }
        }
        .background {
            GeometryReader { space in
                let frame = space.frame(in: .global)
                Color.clear
                    .onAppear { report(frame, isOnScreen) }
                    .onChange(of: frame) { report($0, isOnScreen) }
                    .onChange(of: isOnScreen) { report(frame, $0) }
            }
        }
        .onChange(of: stage.current == id) { isCurrent in
            guard let url else { return }
            if isCurrent {
                playback.play(url, from: stage.positions[url] ?? 0)
            } else {
                stage.remember(url, at: playback.time)
                playback.stop()
            }
        }
        .onChange(of: stage.audible) { playback.isMuted = $0 == nil || $0 != url || stage.current != id }
        .onDisappear {
            if let url, playback.player != nil { stage.remember(url, at: playback.time) }
            playback.stop()
            stage.leave(id)
        }
    }

    private func report(_ frame: CGRect, _ isOnScreen: Bool) {
        if isOnScreen { stage.report(id, at: frame, in: UIScreen.main.bounds.height) } else { stage.leave(id) }
    }
}

struct MuteButton: View {
    let url: URL
    @ObservedObject private var stage = VideoStage.shared

    var body: some View {
        let isOn = stage.audible == url
        Button { stage.audible = isOn ? nil : url } label: {
            Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.caption)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(.black.opacity(0.65), in: .circle)
                .padding(8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Turn sound off" : "Turn sound on")
    }
}

// MARK: Full screen

/// The videos to swipe through: the one that was opened, then those after it in the feed.
@MainActor
final class Reel: ObservableObject {
    @Published private(set) var clips: [Clip]
    @Published var index = 0 { didSet { if index >= clips.count - 2 { Task { await more() } } } }
    /// Off when opened. Once turned on, it stays on for the next videos.
    @Published var isMuted = true
    private let session: FeedSession?
    private var isLoading = false

    init(first: Clip, session: FeedSession?) {
        self.session = session
        clips = [first]
        extend()
    }

    private func extend() {
        guard let session else { return }
        let items = RegionFilter.shared.apply(to: session.feed.items, of: session.source, keeping: nil)
        // Keeps what has been shown, even if the feed has since changed.
        let known = Set(clips.map(\.id))
        let new = Clip.queue(from: clips[clips.count - 1], in: items).filter { !known.contains($0.id) }
        if !new.isEmpty { clips += new }
    }

    /// Loads more of the feed until there is another video, within reason.
    func more() async {
        guard let session, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let count = clips.count
        extend()
        for _ in 0..<3 where clips.count == count && session.feed.hasMore {
            await session.loadMore()
            extend()
        }
    }
}

struct ReelView: View {
    @StateObject private var reel: Reel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(Highlight.setting) private var highlight = Highlight.blue

    init(first: Clip, session: FeedSession?) {
        _reel = StateObject(wrappedValue: Reel(first: first, session: session))
    }

    var body: some View {
        ReelPager(reel: reel, tint: highlight.color) { url in
            // Opens behind this, so this has to go first.
            dismiss()
            openURL(url)
        }
        .ignoresSafeArea()
        .background(.black)
        .overlay(alignment: .top) {
            HStack {
                round("Close", "xmark") { dismiss() }
                Spacer()
                round(reel.isMuted ? "Turn sound on" : "Turn sound off", reel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                    reel.isMuted.toggle()
                }
            }
            .padding(.horizontal)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            VideoStage.shared.isSuspended = true
            Presenter.shared.closeCover = { dismiss() }
            if reel.clips.count < 3 { Task { await reel.more() } }
        }
        .onDisappear {
            VideoStage.shared.isSuspended = false
            Presenter.shared.closeCover = nil
        }
    }

    private func round(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.5), in: .circle)
        }
        .accessibilityLabel(name)
    }
}

/// Pages that move up and down, one for each video.
private struct ReelPager: UIViewControllerRepresentable {
    @ObservedObject var reel: Reel
    let tint: Color
    let open: (URL) -> Void

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .vertical)
        pager.view.backgroundColor = .black
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.setViewControllers([context.coordinator.page(0)], direction: .forward, animated: false)
        context.coordinator.count = reel.clips.count
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.grow(pager)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Page: UIHostingController<AnyView> {
        var index = 0
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: ReelPager
        var count = 0
        private var isMoving = false

        init(_ parent: ReelPager) { self.parent = parent }

        func page(_ index: Int) -> Page {
            let open = parent.open
            let page = Page(rootView: AnyView(
                ReelPage(reel: parent.reel, index: index)
                    .tint(parent.tint)
                    .environment(\.colorScheme, .dark)
                    .environment(\.openURL, OpenURLAction { url in
                        open(url)
                        return .handled
                    })))
            page.index = index
            page.view.backgroundColor = .black
            return page
        }

        /// The pager remembers that there was no next page, until it's given its page again.
        func grow(_ pager: UIPageViewController) {
            guard !isMoving, count != parent.reel.clips.count, let shown = pager.viewControllers?.first else { return }
            count = parent.reel.clips.count
            // Not while SwiftUI is in the middle of an update.
            DispatchQueue.main.async { pager.setViewControllers([shown], direction: .forward, animated: false) }
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? {
            guard let index = (page as? Page)?.index, index > 0 else { return nil }
            return self.page(index - 1)
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? {
            guard let index = (page as? Page)?.index, index + 1 < parent.reel.clips.count else { return nil }
            return self.page(index + 1)
        }

        func pageViewController(_ pager: UIPageViewController, willTransitionTo pages: [UIViewController]) { isMoving = true }

        func pageViewController(
            _ pager: UIPageViewController, didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController], transitionCompleted completed: Bool
        ) {
            isMoving = false
            if completed, let index = (pager.viewControllers?.first as? Page)?.index { parent.reel.index = index }
            grow(pager)
        }
    }
}

private struct ReelPage: View {
    @ObservedObject var reel: Reel
    let index: Int
    @StateObject private var playback = Playback()
    @Environment(\.openURL) private var openURL

    private var clip: Clip { reel.clips[index] }
    private var url: URL? {
        switch clip.media.kind {
        case .photo: nil
        case .video(let url), .gif(let url): url
        }
    }

    var body: some View {
        ZStack {
            RemoteImage(url: clip.media.previewURL, contentMode: .fit)
            if let player = playback.player { PlayerSurface(player: player, gravity: .resizeAspect) }
            if playback.player != nil, !playback.isPlaying {
                Image(systemName: "play.fill").font(.system(size: 54)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .contentShape(.rect)
        .onTapGesture { toggle() }
        .accessibilityAction(named: playback.isPlaying ? "Pause" : "Play") { toggle() }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) { details }
        .onAppear { update(reel.index == index) }
        .onChange(of: reel.index == index) { update($0) }
        .onChange(of: reel.isMuted) { if reel.index == index { playback.isMuted = $0 } }
        .onDisappear { update(false) }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarButton(user: clip.tweet.author, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    NameLabel(user: clip.tweet.author)
                    HandleLine(user: clip.tweet.author)
                }
                Spacer(minLength: 4)
                FollowButton(user: clip.tweet.author)
            }
            if !clip.tweet.plainText.isEmpty {
                Text(clip.tweet.plainText).lineLimit(2).onTapGesture { openURL(clip.tweet.url) }
            }
            if playback.duration > 0 {
                HStack {
                    Slider(
                        value: Binding { min(playback.time, playback.duration) } set: { playback.seek(to: $0) },
                        in: 0...playback.duration)
                        .accessibilityLabel("Position")
                    Text(Format.duration(playback.duration - playback.time)).font(.caption.monospacedDigit())
                }
            }
            TweetActions(tweet: clip.tweet)
        }
        .foregroundStyle(.white)
        .padding()
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func toggle() {
        if playback.isPlaying { playback.pause() } else { update(true) }
    }

    private func update(_ isCurrent: Bool) {
        guard let url else { return }
        if isCurrent {
            playback.isMuted = reel.isMuted
            playback.play(url, from: VideoStage.shared.positions[url] ?? 0)
        } else if playback.player != nil {
            VideoStage.shared.remember(url, at: playback.time)
            playback.stop()
        }
    }
}
