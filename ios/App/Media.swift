import SwiftUI
import AVFoundation
import PhotosUI
import MediaPlayer
import UniformTypeIdentifiers

// Scratch a song from the music library, or a video from Photos or Files (app only).
// A video's sound goes on the tape like any loop; its picture is kept as small frames and shown at the needle,
// so the picture scratches with the sound.

/// The picture of a video loop: small JPEG frames, 15 a second, read once in the background.
final class VideoFrames: ObservableObject {
    static let fps = 15.0
    /// Frames in the video (0: the loop has no picture) and how many are read so far.
    @Published private(set) var total = 0
    @Published private(set) var ready = 0
    @Published private(set) var aspect: CGFloat = 16.0 / 9
    private var frames: [Data?] = []
    private var generator: AVAssetImageGenerator?
    private var ticket = 0, done = 0
    private var shownIndex = -1, shown: UIImage?

    func clear() {
        ticket += 1
        generator?.cancelAllCGImageGeneration()
        generator = nil
        frames = []; total = 0; ready = 0; done = 0; shownIndex = -1; shown = nil
    }

    /// Read the picture of the file at `url` (nothing happens if it has none), for its first `seconds`.
    func load(url: URL, seconds: Double) {
        clear()
        let ticket = self.ticket
        let asset = AVURLAsset(url: url)
        Task { @MainActor [weak self] in
            let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            if tracks.isEmpty { return }
            self?.start(asset: asset, seconds: seconds, ticket: ticket)
        }
    }

    private func start(asset: AVURLAsset, seconds: Double, ticket: Int) {
        guard ticket == self.ticket else { return }
        let n = max(1, Int(seconds * Self.fps))
        frames = Array(repeating: nil, count: n)
        total = n; ready = 0
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true          // upright, however the phone was held
        gen.maximumSize = CGSize(width: 480, height: 480)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        generator = gen
        let fps = Self.fps
        let times = (0..<n).map { NSValue(time: CMTime(seconds: Double($0) / fps, preferredTimescale: 600)) }
        gen.generateCGImagesAsynchronously(forTimes: times) { [weak self] asked, cg, _, result, _ in
            if result == .cancelled { return }
            var data: Data? = nil
            var ratio: CGFloat = 0
            if result == .succeeded, let cg {
                data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.55)
                if cg.height > 0 { ratio = CGFloat(cg.width) / CGFloat(cg.height) }
            }
            let i = Int((CMTimeGetSeconds(asked) * fps).rounded())
            DispatchQueue.main.async {
                guard let self, ticket == self.ticket, i >= 0, i < self.frames.count else { return }
                self.frames[i] = data
                self.done += 1
                if ratio > 0 && abs(ratio - self.aspect) > 0.01 { self.aspect = ratio }
                if self.done % 15 == 0 || self.done >= n { self.ready = self.done }   // the progress bar moves once a second of video
            }
        }
    }

    /// The frame for a moment of the video (the nearest one before it that has been read).
    func image(atSeconds t: Double) -> UIImage? {
        guard total > 0, !frames.isEmpty else { return nil }
        var i = min(frames.count - 1, max(0, Int(t * Self.fps)))
        while i > 0 && frames[i] == nil { i -= 1 }
        if i == shownIndex { return shown }
        guard let d = frames[i], let im = UIImage(data: d) else { return shown }
        shownIndex = i; shown = im
        return im
    }
}

/// The video's picture on the Scratch screen, at the needle. Tap it for the whole screen.
struct VideoScreen: View {
    @ObservedObject var video: VideoFrames
    @ObservedObject var live: LiveState
    let sampleRate: Double
    @State private var full = false

    var body: some View {
        if video.total > 0 && live.state.srcPos >= 0 {
            picture
                .aspectRatio(video.aspect, contentMode: .fit)
                .frame(maxHeight: 240)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).padding(8)
                }
                .contentShape(Rectangle())
                .onTapGesture { full = true }
                .accessibilityLabel("Video. Tap for full screen.")
                .fullScreenCover(isPresented: $full) {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        FullPicture(video: video, live: live, sampleRate: sampleRate)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { full = false }
                    .statusBarHidden()
                    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }      // hands are on the deck, not the phone
                    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
                }
        }
    }

    private var picture: some View {
        ZStack {
            Color.black
            if let im = video.image(atSeconds: live.state.srcPos / sampleRate) {
                Image(uiImage: im).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// The picture alone, filling the screen (inside the full-screen cover, so it redraws 30 times a second by itself).
private struct FullPicture: View {
    @ObservedObject var video: VideoFrames
    @ObservedObject var live: LiveState
    let sampleRate: Double
    var body: some View {
        if let im = video.image(atSeconds: max(0, live.state.srcPos) / sampleRate) {
            Image(uiImage: im).resizable().aspectRatio(contentMode: .fit)
        }
    }
}

/// A video picked in Photos, copied out to a temporary file.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in
            SentTransferredFile(m.url)
        } importing: { received in
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(received.file.lastPathComponent)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.copyItem(at: received.file, to: dst)
            return PickedMovie(url: dst)
        }
    }
}

/// The system's music-library picker, showing only songs whose sound an app may open.
struct MusicPicker: UIViewControllerRepresentable {
    var onPick: (MPMediaItem?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick) }
    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let p = MPMediaPickerController(mediaTypes: .music)
        p.allowsPickingMultipleItems = false
        p.showsCloudItems = false                    // only songs downloaded to this phone
        p.showsItemsWithProtectedAssets = false      // copy-protected songs can't be opened by any other app
        p.prompt = "Only songs you own and have downloaded show here. Apple Music subscription songs are copy-protected."
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ c: MPMediaPickerController, context: Context) {}

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let onPick: (MPMediaItem?) -> Void
        init(_ f: @escaping (MPMediaItem?) -> Void) { onPick = f }
        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPickMediaItems c: MPMediaItemCollection) { onPick(c.items.first) }
        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) { onPick(nil) }
    }
}

/// Rows for Setup's step 2 while a loop plays: a song from the Music app, or a video from Photos or Files.
struct MediaRows: View {
    @ObservedObject var host: AppHost
    @ObservedObject var video: VideoFrames
    @State private var photo: PhotosPickerItem? = nil
    @State private var pickingVideo = false
    @State private var pickingSong = false
    @State private var note: String? = nil

    init(host: AppHost) {
        _host = ObservedObject(wrappedValue: host)
        _video = ObservedObject(wrappedValue: host.video)
    }

    /// The note under step 2 while a loop plays.
    static let footer = "The built-in loop is an “ahhh”, a “fresh”, then a kick, a snare and a hi-hat back to back. "
        + "From a file, a song or a video, the first 4 minutes play round and round; a video's picture shows on the Scratch screen and follows the needle (tap it for full screen).\n"
        + "The Music list shows only songs you own and have downloaded. Songs that come with an Apple Music subscription are copy-protected: "
        + "no other app is allowed to open their sound, so they are left out. Anything saved in Photos or Files can be loaded, a screen recording included."

    // Each row carries its own picker, so the rows stay separate rows of the section they are put in.
    var body: some View {
        Button("Song from the Music app…") { askForMusic() }
            .sheet(isPresented: $pickingSong) {
                MusicPicker { item in
                    pickingSong = false
                    if let item { note = nil; host.setLoop(song: item) }
                }
                .ignoresSafeArea()
            }
        PhotosPicker(selection: $photo, matching: .videos) { Text("Video from Photos…") }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                note = nil
                host.loading(true)
                Task { @MainActor in
                    let movie = try? await item.loadTransferable(type: PickedMovie.self)
                    photo = nil
                    if let movie { host.setLoop(file: movie.url, deleteAfter: true) }
                    else { host.loading(false); note = "That video couldn't be copied out of Photos." }
                }
            }
        Button("Video from Files…") { pickingVideo = true }
            .fileImporter(isPresented: $pickingVideo, allowedContentTypes: [.movie]) { r in
                if case .success(let url) = r { note = nil; host.setLoop(file: url, deleteAfter: false) }
            }
        if host.loopBusy {
            HStack(spacing: 10) { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
        } else if video.total > 0 && video.ready < video.total {
            ProgressView(value: Double(video.ready), total: Double(video.total)) {
                Text("Reading the picture").font(.footnote).foregroundStyle(.secondary)
            }
        }
        if let note { Text(note).font(.footnote).foregroundStyle(Theme.red) }
    }

    private func askForMusic() {
        MPMediaLibrary.requestAuthorization { status in
            DispatchQueue.main.async {
                if status == .authorized { pickingSong = true }
                else { note = "LiveSkratch isn't allowed to see your music. Turn on Media & Apple Music for LiveSkratch in the Settings app." }
            }
        }
    }
}
