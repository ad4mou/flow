import AppKit

/// Cover art for the playing track, fetched lazily from Music.app and kept in
/// memory and on disk (`~/Library/Caches/Flow/artwork`), keyed per album.
@MainActor
final class ArtworkCache {
    private var memory: [String: NSImage] = [:]
    private var missing: Set<String> = []

    /// Returns the cached image for `key`, or fetches the current track's art.
    func artworkForCurrentTrack(key: String) async -> NSImage? {
        if let image = memory[key] { return image }
        if missing.contains(key) { return nil }

        let file = AppPaths.artwork.appendingPathComponent(Self.fileName(for: key))
        if let image = NSImage(contentsOf: file) {
            memory[key] = image
            return image
        }

        guard let data = try? await MusicController.currentArtwork(), let image = NSImage(data: data) else {
            missing.insert(key)
            return nil
        }
        memory[key] = image
        let fileData = data
        Task.detached(priority: .utility) { try? fileData.write(to: file, options: .atomic) }
        return image
    }

    private static func fileName(for key: String) -> String {
        // Stable, filesystem-safe name.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 // FNV-1a
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }
}
