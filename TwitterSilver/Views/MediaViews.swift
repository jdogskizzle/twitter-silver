import AVKit
import SilverCore
import SwiftUI

/// Like `AsyncImage`, but it keeps decoded images and survives fast scrolling.
struct RemoteImage: View {
    let url: URL?
    var placeholder: String?
    var contentMode = ContentMode.fill
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                Rectangle().fill(.quaternary)
                if let placeholder {
                    Image(systemName: placeholder).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ImageLoader.image(url)
        }
    }
}

@MainActor
private enum ImageLoader {
    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 150_000_000
        return cache
    }()
    /// Pictures are public, so they're fetched without the session's cookies.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = .shared
        return URLSession(configuration: configuration)
    }()

    static func image(_ url: URL) async -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let (data, _) = try? await session.data(from: url),
              let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        cache.setObject(image, forKey: url as NSURL, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}

struct MediaGrid: View {
    let tweet: Tweet
    @State private var opened: Opened?
    @Environment(\.feedSession) private var session

    private struct Opened: Identifiable { let id: Int }
    private var media: [Media] { tweet.media }

    var body: some View {
        Group {
            if media.count == 1 {
                // Very tall pictures are cropped here and shown whole when opened.
                tile(0).aspectRatio(max(media[0].aspectRatio, 0.75), contentMode: .fit)
            } else {
                HStack(spacing: 2) {
                    ForEach(0..<2, id: \.self) { column in
                        VStack(spacing: 2) {
                            ForEach(tiles(in: column), id: \.self, content: tile)
                        }
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
            }
        }
        .outlined()
        .fullScreenCover(item: $opened) { opened in
            if media[opened.id].kind == .photo {
                MediaViewer(media: media, index: opened.id)
            } else {
                ReelView(first: Clip(tweet: tweet, media: media[opened.id]), session: session)
            }
        }
    }

    /// Three items go one on the left and two on the right; four go in rows.
    private func tiles(in column: Int) -> [Int] {
        media.count == 3 ? (column == 0 ? [0] : [1, 2]) : media.indices.filter { $0 % 2 == column }
    }

    @ViewBuilder private func tile(_ index: Int) -> some View {
        let item = media[index]
        if item.kind == .photo {
            photo(item, index)
        } else {
            InlineVideo(media: item) { opened = Opened(id: index) }
        }
    }

    private func photo(_ item: Media, _ index: Int) -> some View {
        Button { opened = Opened(id: index) } label: {
            Color.clear
                .overlay { RemoteImage(url: item.previewURL) }
                .clipped()
                .overlay(alignment: .bottomLeading) {
                    if item.altText != nil { MediaLabel(text: "ALT") }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.altText ?? "Image")
    }
}

/// A few letters in the corner of a picture or video.
struct MediaLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.bold().monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.black.opacity(0.65), in: .rect(cornerRadius: 4))
            .padding(8)
    }
}

private struct MediaViewer: View {
    let media: [Media]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SimpleNavigation {
            TabView(selection: $index) {
                ForEach(Array(media.enumerated()), id: \.offset) { offset, item in
                    Group {
                        switch item.kind {
                        case .photo: ZoomableImage(url: item.largeURL, label: item.altText)
                        case .video(let url): Player(url: url, loops: VideoLoops.applies(to: item, VideoLoops.inFullScreen), isCurrent: offset == index)
                        case .gif(let url): Player(url: url, loops: true, isCurrent: offset == index)
                        }
                    }
                    .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: media.count > 1 ? .automatic : .never))
            .background(.black)
            .ignoresSafeArea()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if media[index].kind == .photo { ShareButton(url: media[index].largeURL) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if media[index].kind == .photo, let text = media[index].altText {
                    Text(text).font(.footnote).foregroundStyle(.white).lineLimit(6).padding()
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private extension Media {
    var largeURL: URL { 
        var parts = URLComponents(url: previewURL, resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "name", value: "large")]
        return parts?.url ?? previewURL
    }
}

private struct ZoomableImage: View {
    let url: URL
    let label: String?
    @State private var scale = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero

    var body: some View {
        RemoteImage(url: url, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(max(1, scale * pinch))
            .offset(x: offset.width + drag.width, y: offset.height + drag.height)
            .gesture(MagnificationGesture()
                .updating($pinch) { value, state, _ in state = value }
                .onEnded { value in set(scale * value) })
            // Swiping between pictures has to keep working until this one is zoomed.
            .gesture(DragGesture()
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in
                    offset.width += value.translation.width
                    offset.height += value.translation.height
                }, including: scale > 1 ? .all : .subviews)
            .onTapGesture(count: 2) { withAnimation { set(scale > 1 ? 1 : 2.5) } }
            .accessibilityLabel(label ?? "Image")
    }

    private func set(_ value: Double) {
        scale = min(max(value, 1), 6)
        if scale == 1 { offset = .zero }
    }
}

private struct Player: View {
    let isCurrent: Bool
    @State private var player: AVQueuePlayer
    @State private var looper: AVPlayerLooper?
    @State private var hasEnded = false
    private let url: URL
    private let loops: Bool

    init(url: URL, loops: Bool, isCurrent: Bool) {
        self.url = url
        self.loops = loops
        self.isCurrent = isCurrent
        _player = State(initialValue: AVQueuePlayer())
    }

    var body: some View {
        VideoPlayer(player: player)
            .overlay {
                if hasEnded {
                    Button {
                        player.seek(to: .zero)
                        player.play()
                    } label: { WatchAgain() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime).receive(on: DispatchQueue.main)) {
                if !loops, $0.object as? AVPlayerItem === player.currentItem { hasEnded = true }
            }
            // Also when its own controls start it again.
            .onReceive(player.publisher(for: \.rate).receive(on: DispatchQueue.main)) { if $0 > 0 { hasEnded = false } }
            .onAppear {
                guard player.items().isEmpty, looper == nil else { return }
                let item = AVPlayerItem(url: url)
                if loops {
                    looper = AVPlayerLooper(player: player, templateItem: item)
                } else {
                    // Stays on the last frame instead of going blank.
                    player.actionAtItemEnd = .pause
                    player.insert(item, after: nil)
                }
                player.isMuted = true
                if isCurrent { player.play() }
            }
            .onChange(of: isCurrent) { isCurrent in isCurrent ? player.play() : player.pause() }
            .onDisappear { player.pause() }
    }
}
