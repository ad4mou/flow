import AppKit
import ImageIO
import Observation
import UniformTypeIdentifiers

/// One album's cover art, observed individually so a row only redraws when
/// *its* image arrives, not when any image in the library does.
@MainActor
@Observable
final class Artwork {
    fileprivate(set) var thumbnail: NSImage?
    fileprivate(set) var full: NSImage?
    /// Characteristic colours, for tinting headers and the background.
    fileprivate(set) var colors: [RGB] = []
    @ObservationIgnored fileprivate var state = State.idle

    enum State { case idle, loading, loaded, missing }
}

/// Lazily loads cover art from Music.app, keyed per album.
///
/// - Thumbnails (160 px JPEG) are cached on disk in
///   `~/Library/Caches/Flow/artwork`, so after the first run they load from disk.
/// - Missing thumbnails are fetched one at a time from Music (≈15 ms each).
///   The most recently requested (i.e. on-screen) art goes first, and the rest
///   of the library is prefetched in the background when idle.
/// - Full-size art is only fetched for the song that's playing.
/// - A song can have its own cover in `~/Library/Application Support/Flow/
///   track-covers/<persistent ID>.jpg`. It wins over Music's art, which is how
///   songs downloaded from YouTube (no artwork) get their video's thumbnail.
@MainActor
final class ArtworkStore {
    private var entries: [String: Artwork] = [:]
    /// Pending fetches: key → a track ID with that artwork. Newest last.
    private var pending: [(key: String, trackID: String)] = []
    private var prefetch: [(key: String, trackID: String)] = []
    private var worker: Task<Void, Never>?

    private nonisolated static let thumbDirectory: URL = {
        let url = AppPaths.artwork.appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// Folder of per-song covers, named `<persistent ID>.jpg`.
    nonisolated static let customDirectory = AppPaths.support.appendingPathComponent("track-covers", isDirectory: true)

    private nonisolated static func customURL(for trackID: String) -> URL {
        customDirectory.appendingPathComponent("\(trackID).jpg")
    }

    /// The artwork object for a track. Triggers a load the first time.
    func artwork(for track: Track) -> Artwork {
        let key = track.artworkKey
        let entry = entries[key] ?? {
            let e = Artwork()
            entries[key] = e
            return e
        }()
        // A cover added since the last attempt (e.g. a new track-covers file).
        if entry.state == .missing, FileManager.default.fileExists(atPath: Self.customURL(for: track.id).path) {
            entry.state = .idle
        }
        if entry.state == .idle {
            entry.state = .loading
            load(key: key, trackID: track.id, into: entry)
        }
        return entry
    }

    /// Queues every album in the library for background fetching.
    func prefetchAll(_ tracks: [Track]) {
        var seen = Set(entries.keys)
        prefetch = tracks.compactMap { track in
            seen.insert(track.artworkKey).inserted ? (track.artworkKey, track.id) : nil
        }
        startWorker()
    }

    /// Full-size art for the playing song (fetched from Music's current track).
    func loadFull(for track: Track?) async -> Artwork? {
        guard let track else { return nil }
        let entry = artwork(for: track)
        if entry.full != nil { return entry }
        if let custom = NSImage(contentsOf: Self.customURL(for: track.id)) {
            entry.full = custom
            return entry
        }
        guard let data = try? await MusicController.currentArtwork(),
              let image = NSImage(data: data) else { return entry }
        entry.full = image
        if entry.colors.isEmpty || entry.thumbnail == nil {
            let processed = await Self.process(data, writeTo: Self.thumbURL(for: track.artworkKey))
            apply(processed, to: entry)
        }
        return entry
    }

    // MARK: Loading

    private func load(key: String, trackID: String, into entry: Artwork) {
        let url = Self.thumbURL(for: key)
        let customURL = Self.customURL(for: trackID)
        Task {
            let cached = await Task.detached(priority: .userInitiated) { () -> Processed? in
                if let custom = try? Data(contentsOf: customURL), let thumb = Self.makeThumbnail(custom) {
                    return Self.processThumbnail(thumb)
                }
                guard let data = try? Data(contentsOf: url) else { return nil }
                return Self.processThumbnail(data)
            }.value
            if let cached {
                apply(cached, to: entry)
            } else {
                pending.append((key, trackID))
                startWorker()
            }
        }
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, let job = self.nextJob() {
                await self.fetch(job)
            }
            self?.worker = nil
        }
    }

    private func nextJob() -> (key: String, trackID: String)? {
        if let job = pending.popLast() { return job }
        while let job = prefetch.popLast() {
            if entries[job.key]?.state == .loaded { continue }
            return job
        }
        return nil
    }

    private func fetch(_ job: (key: String, trackID: String)) async {
        let entry = entries[job.key] ?? {
            let e = Artwork()
            entries[job.key] = e
            return e
        }()
        guard entry.state != .loaded else { return }
        entry.state = .loading
        guard let data = try? await MusicController.artworkData(trackID: job.trackID) else {
            entry.state = .missing
            return
        }
        let processed = await Self.process(data, writeTo: Self.thumbURL(for: job.key))
        apply(processed, to: entry)
    }

    private func apply(_ processed: Processed?, to entry: Artwork) {
        guard let processed, let image = NSImage(data: processed.thumbnailData) else {
            entry.state = .missing
            return
        }
        entry.thumbnail = image
        entry.colors = processed.colors
        entry.state = .loaded
    }

    // MARK: Image processing (off the main thread)

    private struct Processed: Sendable {
        let thumbnailData: Data
        let colors: [RGB]
    }

    private static func process(_ data: Data, writeTo url: URL) async -> Processed? {
        await Task.detached(priority: .utility) {
            guard let thumb = makeThumbnail(data) else { return nil }
            try? thumb.write(to: url, options: .atomic)
            return processThumbnail(thumb)
        }.value
    }

    private nonisolated static func processThumbnail(_ data: Data) -> Processed? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return Processed(thumbnailData: data, colors: ColorExtractor.palette(from: image))
    }

    /// Downscales to 160 px and re-encodes as JPEG (~10 KB instead of ~400 KB).
    private nonisolated static func makeThumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private nonisolated static func thumbURL(for key: String) -> URL {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 // FNV-1a: stable, filesystem-safe name
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return thumbDirectory.appendingPathComponent(String(hash, radix: 16) + ".jpg")
    }
}
