import PhotosUI
import SilverCore
import SwiftUI
import UniformTypeIdentifiers

/// A tweet, or thread, being written.
struct Draft: Identifiable {
    let id = UUID()
    var text = ""
    var replyingTo: Tweet?
    var quoting: Tweet?
}

struct ComposeView: View {
    let draft: Draft
    @Environment(\.dismiss) private var dismiss
    @State private var texts: [String]
    @State private var files: [Attachment] = []
    @State private var picks = false
    @State private var isPreparing = false
    @State private var isSending = false
    @State private var confirmsDiscard = false
    @State private var problem: String?
    /// The last part of a thread that went out, if a later one failed.
    @State private var lastSent: String?
    /// Whether the site's own composer was opened from here, which may have sent this.
    @State private var showsSite = false
    @FocusState private var focus: Int?

    init(draft: Draft) {
        self.draft = draft
        _texts = State(initialValue: [draft.text])
    }

    var body: some View {
        SimpleNavigation {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let handle = Account.shared.handle, Account.shared.slots.count > 1 {
                        Text("Tweeting as @\(handle)").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let tweet = draft.replyingTo {
                        Text("Replying to @\(tweet.author.handle)").foregroundStyle(.secondary)
                        quoted(tweet)
                    }
                    ForEach(texts.indices, id: \.self) { index in
                        field(index)
                        if index == 0 {
                            attachments
                            if let tweet = draft.quoting { quoted(tweet) }
                        }
                    }
                }
                .padding()
                .disabled(isSending)
            }
            .safeAreaInset(edge: .bottom) { bar }
            .navigationTitle(draft.replyingTo != nil ? "Reply" : draft.quoting != nil ? "Quote Tweet" : "New Tweet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasContent { confirmsDiscard = true } else { dismiss() } }
                        .disabled(isSending)
                        .confirmationDialog("Discard this Tweet?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(texts.count > 1 ? "Tweet all" : draft.replyingTo != nil ? "Reply" : "Tweet") { Task { await send() } }
                            .disabled(!canSend)
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasContent || isSending)
        .onAppear { focus = 0 }
        .sheet(isPresented: $picks) {
            MediaPicker(limit: 4 - files.count) { results in
                picks = false
                Task { await add(results) }
            }
        }
        .sheet(isPresented: $showsSite) { BrowserView(title: "Tweet", url: sitePage, closesAfterLogin: false) }
        .alert("Couldn’t send", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }, presenting: problem) { _ in
            Button("Write it on Twitter") { showsSite = true }
            Button("OK", role: .cancel) {}
        } message: {
            Text($0)
        }
    }

    private func field(_ index: Int) -> some View {
        ZStack(alignment: .topLeading) {
            if texts[index].isEmpty {
                Text(index > 0 ? "Add another Tweet" : draft.replyingTo != nil ? "Tweet your reply" : "What’s happening?")
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .accessibilityHidden(true)
            }
            // The hidden copy makes the editor as tall as its text.
            Text(texts[index] + "\n").padding(.top, 8).padding(.leading, 5).opacity(0).accessibilityHidden(true)
            TextEditor(text: $texts[index]).focused($focus, equals: index).accessibilityLabel("Tweet text")
        }
        .font(.title3)
        .frame(minHeight: 80)
    }

    private var bar: some View {
        HStack(spacing: 20) {
            Button("Add photos or video", systemImage: "photo") { picks = true }
                .disabled(files.count >= 4 || files.contains { !$0.type.hasPrefix("image/jpeg") })
            Button("Add another Tweet", systemImage: "plus.circle") {
                texts.append("")
                focus = texts.count - 1
            }
            .disabled(texts.last?.isEmpty != false)
            Button("More options on Twitter", systemImage: "ellipsis.circle") { showsSite = true }
            if isPreparing { ProgressView() }
            Spacer()
            let left = TweetLength.limit - TweetLength.of(texts[min(focus ?? 0, texts.count - 1)])
            Text("\(left)").monospacedDigit().foregroundStyle(left < 0 ? Color.red : Color.secondary)
                .accessibilityLabel("\(left) characters left")
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .disabled(isSending)
        .padding()
        .background(.bar)
    }

    @ViewBuilder private var attachments: some View {
        if !files.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(files) { file in
                        Group {
                            if let image = UIImage(data: file.data) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Image(systemName: "video.fill").font(.largeTitle).frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(.quaternary)
                            }
                        }
                        .frame(width: 130, height: 130)
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay(alignment: .topTrailing) {
                            Button("Remove", systemImage: "xmark.circle.fill") { files.removeAll { $0.id == file.id } }
                                .labelStyle(.iconOnly)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.7))
                                .font(.title2)
                                .padding(6)
                        }
                    }
                }
            }
        }
    }

    private func quoted(_ tweet: Tweet) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TweetByline(tweet: tweet)
            Text(tweet.plainText).font(.subheadline).lineLimit(5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .outlined()
        .allowsHitTesting(false)
    }

    private var hasContent: Bool { texts.contains { !$0.isEmpty && $0 != draft.text } || !files.isEmpty }

    private var canSend: Bool {
        !isPreparing && texts.allSatisfy { TweetLength.of($0) <= TweetLength.limit }
            && texts.enumerated().allSatisfy { index, text in
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || index == 0 && (!files.isEmpty || draft.quoting != nil)
            }
    }

    private var sitePage: URL {
        SiteActions.composer(
            texts[0], replyingTo: lastSent ?? draft.replyingTo?.id, quoting: lastSent == nil ? draft.quoting?.url : nil)
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            // Each part that goes out is dropped, so trying again never sends it twice.
            while let text = texts.first {
                lastSent = try await SiteActions.shared.tweet(
                    text, replyingTo: lastSent ?? draft.replyingTo?.id,
                    quoting: lastSent == nil ? draft.quoting?.url : nil, files: files)
                files = []
                if texts.count == 1 { break }
                texts.removeFirst()
            }
            Haptics.sent()
            dismiss()
        } catch let error as SiteActions.Problem where error.isUncertain {
            problem = "\(error.localizedDescription) It may have been sent anyway, so look at your profile before trying again."
        } catch {
            problem = error.localizedDescription
        }
    }

    private func add(_ results: [NSItemProvider]) async {
        isPreparing = true
        defer { isPreparing = false }
        for provider in results {
            guard let file = await MediaPicker.attachment(provider) else {
                problem = "One of those couldn’t be added. Videos can be up to 60 MB here."
                continue
            }
            // Twitter takes four pictures, or one GIF or video.
            if file.type != "image/jpeg" {
                files = [file]
                return
            }
            files.append(file)
        }
    }
}

/// Apple's photo picker, which needs no permission to the library.
private struct MediaPicker: UIViewControllerRepresentable {
    let limit: Int
    let done: ([NSItemProvider]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = max(limit, 1)
        configuration.filter = .any(of: [.images, .videos])
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let done: ([NSItemProvider]) -> Void
        init(done: @escaping ([NSItemProvider]) -> Void) { self.done = done }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            done(results.map(\.itemProvider))
        }
    }

    static func attachment(_ provider: NSItemProvider) async -> Attachment? {
        if provider.hasItemConformingToTypeIdentifier(UTType.gif.identifier) {
            guard let data = await data(provider, .gif), data.count <= 15_000_000 else { return nil }
            return Attachment(name: "image.gif", type: "image/gif", data: data)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            guard let data = await data(provider, .movie), data.count <= 60_000_000 else { return nil }
            let isMP4 = provider.hasItemConformingToTypeIdentifier(UTType.mpeg4Movie.identifier)
            return Attachment(name: isMP4 ? "video.mp4" : "video.mov", type: isMP4 ? "video/mp4" : "video/quicktime", data: data)
        }
        guard let data = await data(provider, .image), let image = UIImage(data: data) else { return nil }
        // Redrawn as JPEG: the site doesn't take HEIC, and this leaves out where it was taken.
        let scale = min(1, 4096 / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return Attachment(name: "image.jpg", type: "image/jpeg", data: jpeg)
    }

    private static func data(_ provider: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
