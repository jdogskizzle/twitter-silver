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

/// Whether videos start over by themselves. GIFs always do.
enum VideoLoops {
    static let inFeed = "loopsInFeed"
    static let inFullScreen = "loopsInFullScreen"

    static func applies(to media: Media, _ setting: String) -> Bool {
        if case .gif = media.kind { return true }
        return UserDefaults.standard.bool(forKey: setting)
    }
}

/// Shown over a video that has come to its end.
struct WatchAgain: View {
    var body: some View {
        Label("Watch again", systemImage: "arrow.counterclockwise")
            .font(.subheadline.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.black.opacity(0.7), in: .capsule)
    }
}

/// Plays one video. Sound is always off to begin with.
@MainActor
final class Playback: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var time = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var isPlaying = false
    /// It reached its end and stays there. Playing starts it over.
    @Published private(set) var hasEnded = false
    private var loops = false
    @Published var isMuted = true {
        didSet {
            guard isMuted != oldValue else { return }
            player?.isMuted = isMuted
            if isMuted { Sound.turnOff() } else { Sound.turnOn() }
        }
    }
    private var events: [AnyCancellable] = []

    func play(_ url: URL, from start: Double = 0, loops: Bool = false) {
        self.loops = loops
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
                    .sink { [weak self] _ in self?.reachedEnd() },
                // iOS stops videos when the app is put away.
                NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in if let self, isPlaying { self.player?.play() } },
            ]
            self.player = player
        }
        if hasEnded { seek(to: 0) }
        isPlaying = true
        player?.play()
    }

    func reachedEnd() {
        if loops { return seek(to: 0) }
        pause()
        hasEnded = true
    }

    /// Where to go on from next time.
    var place: Double { hasEnded ? 0 : time }

    func pause() {
        isPlaying = false
        player?.pause()
    }

    func seek(to seconds: Double) {
        hasEnded = false
        time = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        pause()
        hasEnded = false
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

/// Knows which one video in the feeds is playing. Nothing plays until it's tapped.
@MainActor
final class VideoStage: ObservableObject {
    static let shared = VideoStage()

    @Published private(set) var current: UUID?
    /// Where each video was left, so that it goes on from there, full screen too.
    private(set) var positions: [URL: Double] = [:]

    func start(_ id: UUID) { current = id }
    func leave(_ id: UUID) { if current == id { current = nil } }
    func clear() { current = nil }
    func remember(_ url: URL, at seconds: Double) { positions[url] = seconds }
}

/// A video in a tweet. A tap plays or pauses it, and a button opens it full screen.
struct InlineVideo: View {
    let media: Media
    let expand: () -> Void
    @State private var id = UUID()
    @StateObject private var playback = Playback()
    @ObservedObject private var stage = VideoStage.shared
    @Environment(\.isOnScreen) private var isOnScreen

    private var isVideo: Bool { if case .video = media.kind { true } else { false } }

    var body: some View {
        Button(action: toggle) {
            Color.clear
                .overlay { RemoteImage(url: media.previewURL) }
                .overlay { if let player = playback.player { PlayerSurface(player: player, gravity: .resizeAspectFill) } }
                .clipped()
                .overlay {
                    if playback.hasEnded {
                        WatchAgain()
                    } else if !playback.isPlaying {
                        Image(systemName: "play.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .padding(16)
                            .background(.tint, in: .circle)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(media.altText ?? (isVideo ? "Video" : "GIF"))
        .accessibilityHint(playback.isPlaying ? "Pauses" : playback.hasEnded ? "Plays again" : "Plays")
        .overlay(alignment: .bottomLeading) {
            if !isVideo {
                MediaLabel(text: "GIF").allowsHitTesting(false)
            } else if let length = media.duration ?? (playback.duration > 0 ? playback.duration : nil) {
                MediaLabel(text: Format.duration(max(0, length - playback.time))).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 0) {
                if isVideo, playback.player != nil {
                    control(
                        playback.isMuted ? "Turn sound on" : "Turn sound off",
                        playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { playback.isMuted.toggle() }
                }
                control("Full screen", "arrow.up.left.and.arrow.down.right") {
                    // Leaves its place behind for the full screen one to go on from.
                    stop()
                    stage.clear()
                    expand()
                }
            }
            .padding(4)
        }
        .background {
            GeometryReader { space in
                let frame = space.frame(in: .global)
                Color.clear.onChange(of: frame.maxY < 60 || frame.minY > UIScreen.main.bounds.height - 60) { if $0 { stage.leave(id) } }
            }
        }
        .onChange(of: stage.current == id) { if !$0 { stop() } }
        .onChange(of: isOnScreen) { if !$0 { stage.leave(id) } }
        .onDisappear {
            stop()
            stage.leave(id)
        }
    }

    private func toggle() {
        guard let url = media.videoURL else { return }
        if playback.isPlaying {
            playback.pause()
        } else {
            stage.start(id)
            playback.play(url, from: stage.positions[url] ?? 0, loops: VideoLoops.applies(to: media, VideoLoops.inFeed))
        }
    }

    private func stop() {
        guard let url = media.videoURL, playback.player != nil else { return }
        stage.remember(url, at: playback.place)
        playback.stop()
    }

    private func control(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.65), in: .circle)
                .padding(5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

private extension Media {
    var videoURL: URL? {
        switch kind {
        case .photo: nil
        case .video(let url), .gif(let url): url
        }
    }
}

// MARK: Full screen

/// What comes after a full screen video.
enum NextVideos: String {
    case timeline, twitter

    static let setting = "nextVideos"
    static var chosen: NextVideos {
        UserDefaults.standard.string(forKey: setting).flatMap(NextVideos.init) ?? .timeline
    }
}

/// The videos to swipe through: the one that was opened, then those after it.
@MainActor
final class Reel: ObservableObject {
    @Published private(set) var clips: [Clip]
    @Published var index = 0 { didSet { if index >= clips.count - 2 { Task { await more() } } } }
    /// On when opened. Once turned off, it stays off for the next videos.
    @Published var isMuted = true
    /// While a finger is on the video's timeline.
    var isSeeking = false
    /// Set when Twitter's own videos didn't come, and the timeline's are used instead.
    @Published private(set) var fellBack = false
    private let timeline: FeedSession?
    private var picks: FeedSession?
    private var isLoading = false

    /// The sessions are for tests to bring their own.
    init(first: Clip, timeline: FeedSession?, next: NextVideos = .chosen, picks: FeedSession? = nil) {
        self.timeline = timeline
        clips = [first]
        if next == .twitter {
            self.picks = picks ?? FeedSession(.videos(id: first.tweet.id, handle: first.tweet.author.handle))
        }
        extend()
    }

    private func extend() {
        guard let session = picks ?? timeline else { return }
        let items = RegionFilter.shared.apply(to: session.feed.items, of: session.source, keeping: nil)
        // Keeps what has been shown, even if the feed has since changed.
        let known = Set(clips.map(\.id))
        let queue = picks == nil ? Clip.queue(from: clips[clips.count - 1], in: items) : Clip.all(in: items)
        var seen = known
        let new = queue.filter { seen.insert($0.id).inserted }
        if !new.isEmpty { clips += new }
    }

    /// Loads more until there is another video, within reason.
    func more() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let count = clips.count
        if let picks {
            await picks.start()
            extend()
            if clips.count == 1, picks.phase != .loaded || !picks.feed.hasMore {
                self.picks = nil
                fellBack = true
                extend()
            }
        }
        guard let session = picks ?? timeline else { return }
        extend()
        for _ in 0..<3 where clips.count == count && session.feed.hasMore {
            await session.loadMore()
            extend()
        }
    }
}

struct ReelView: View {
    @StateObject private var reel: Reel
    /// How far a finger has pulled the whole thing away.
    @State private var pull = CGSize.zero
    @State private var showsNotice = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(Highlight.setting) private var highlight = Highlight.blue

    init(first: Clip, session: FeedSession?) {
        _reel = StateObject(wrappedValue: Reel(first: first, timeline: session))
    }

    var body: some View {
        ReelPager(reel: reel, tint: highlight.color, pull: pulled) { url in
            // Opens behind this, so this has to go first.
            dismiss()
            openURL(url)
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            VStack {
                HStack {
                    round("Close", "xmark") { dismiss() }
                    Spacer()
                    round(reel.isMuted ? "Turn sound on" : "Turn sound off", reel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                        reel.isMuted.toggle()
                    }
                }
                if showsNotice {
                    Text("Twitter’s picks didn’t load. Next videos are from the timeline.")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.7), in: .capsule)
                }
            }
            .padding(.horizontal)
        }
        .offset(pull)
        .showsWhatIsBehind()
        .accessibilityAction(.escape) { dismiss() }
        .preferredColorScheme(.dark)
        .onAppear {
            VideoStage.shared.clear()
            Presenter.shared.closeCover = { dismiss() }
            if reel.clips.count < 3 { Task { await reel.more() } }
        }
        .onChange(of: reel.fellBack) { _ in
            showsNotice = true
            Task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                withAnimation { showsNotice = false }
            }
        }
        .onDisappear { Presenter.shared.closeCover = nil }
    }

    private func pulled(_ event: ReelPager.Pull) {
        switch event {
        case .moved(let distance): pull = distance
        case .cancelled: withAnimation(.easeOut(duration: 0.2)) { pull = .zero }
        case .left(let isSideways):
            let screen = UIScreen.main.bounds
            withAnimation(.easeOut(duration: 0.2)) {
                pull = isSideways ? CGSize(width: screen.width, height: 0) : CGSize(width: 0, height: screen.height)
            }
            Task {
                try? await Task.sleep(nanoseconds: 200_000_000)
                // It's already out of sight.
                var atOnce = Transaction()
                atOnce.disablesAnimations = true
                withTransaction(atOnce) { dismiss() }
            }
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
struct ReelPager: UIViewControllerRepresentable {
    @ObservedObject var reel: Reel
    let tint: Color
    let pull: (Pull) -> Void
    let open: (URL) -> Void

    /// Swiping the video away: right from any, or down from the first.
    enum Pull {
        case moved(CGSize)
        case cancelled
        case left(sideways: Bool)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .vertical)
        pager.view.backgroundColor = .black
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.setViewControllers([context.coordinator.page(0)], direction: .forward, animated: false)
        context.coordinator.count = reel.clips.count
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pager.view.addGestureRecognizer(pan)
        // Paging waits until this has passed on the swipe, which it does as soon as the finger moves.
        for case let scroll as UIScrollView in pager.view.subviews { scroll.panGestureRecognizer.require(toFail: pan) }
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
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: ReelPager
        var count = 0
        private var isMoving = false

        init(_ parent: ReelPager) { self.parent = parent }

        private var isSideways = false

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Dragging along the video's timeline goes right too.
            var view = touch.view
            while let each = view {
                if each is UISlider { return false }
                view = each.superview
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, !parent.reel.isSeeking else { return false }
            let speed = pan.velocity(in: nil)
            isSideways = abs(speed.x) > abs(speed.y)
            return isSideways ? speed.x > 0 : speed.y > 0 && parent.reel.index == 0 && !isMoving
        }

        @objc func panned(_ pan: UIPanGestureRecognizer) {
            // In the window, as the view itself moves along.
            let (moved, speed) = (pan.translation(in: nil), pan.velocity(in: nil))
            let (distance, pace) = isSideways ? (moved.x, speed.x) : (moved.y, speed.y)
            switch pan.state {
            case .changed:
                if parent.reel.isSeeking {
                    // Cancels it.
                    pan.isEnabled = false
                    pan.isEnabled = true
                    return
                }
                parent.pull(.moved(isSideways ? CGSize(width: max(0, distance), height: 0) : CGSize(width: 0, height: max(0, distance))))
            case .ended where Self.leaves(distance: distance, pace: pace): parent.pull(.left(sideways: isSideways))
            case .ended, .cancelled, .failed: parent.pull(.cancelled)
            default: break
            }
        }

        /// A long pull or a quick flick, unless it ends by going back.
        static func leaves(distance: CGFloat, pace: CGFloat) -> Bool {
            pace > -100 && (distance > 120 || (distance > 20 && pace > 600))
        }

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
    private var url: URL? { clip.media.videoURL }

    var body: some View {
        ZStack {
            RemoteImage(url: clip.media.previewURL, contentMode: .fit)
            if let player = playback.player { PlayerSurface(player: player, gravity: .resizeAspect) }
            if playback.hasEnded {
                WatchAgain()
            } else if playback.player != nil, !playback.isPlaying {
                Image(systemName: "play.fill").font(.system(size: 54)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .contentShape(.rect)
        .onTapGesture { toggle() }
        .accessibilityAction(named: playback.isPlaying ? "Pause" : playback.hasEnded ? "Watch again" : "Play") { toggle() }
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
                        in: 0...playback.duration,
                        onEditingChanged: { reel.isSeeking = $0 })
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
            playback.play(
                url, from: VideoStage.shared.positions[url] ?? 0,
                loops: VideoLoops.applies(to: clip.media, VideoLoops.inFullScreen))
        } else if playback.player != nil {
            VideoStage.shared.remember(url, at: playback.place)
            playback.stop()
        }
    }
}
