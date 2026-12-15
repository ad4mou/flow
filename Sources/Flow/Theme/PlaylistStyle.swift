import AppKit
import SwiftUI

/// How a playlist's cover looks: a mosaic of its album art, or a memorable
/// symbol/emoji on a gradient. Saved per playlist (by persistent ID).
struct PlaylistStyle: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case image, mosaic, symbol, emoji

        var label: String {
            switch self {
            case .image: "Cover"
            case .mosaic: "Album Art"
            case .symbol: "Symbol"
            case .emoji: "Emoji"
            }
        }
    }

    var kind: Kind
    var symbol = "music.note"
    var emoji = "🎧"
    /// Index into `PlaylistStyle.gradients`.
    var gradient = 0

    var colors: [Color] { Self.gradients[gradient % Self.gradients.count].map { RGB(hex: $0).color } }
    var primaryColor: RGB { RGB(hex: Self.gradients[gradient % Self.gradients.count][0]) }

    static let gradients: [[String]] = [
        ["#FF512F", "#DD2476"], // red → pink
        ["#F7971E", "#FFD200"], // orange → yellow
        ["#11998E", "#38EF7D"], // teal → green
        ["#00C6FF", "#0072FF"], // sky → blue
        ["#8E2DE2", "#4A00E0"], // violet
        ["#FC466B", "#3F5EFB"], // pink → indigo
        ["#F953C6", "#B91D73"], // magenta
        ["#43CEA2", "#185A9D"], // mint → navy
        ["#FF9966", "#FF5E62"], // peach
        ["#C471F5", "#FA71CD"], // lilac
        ["#232526", "#414345"], // graphite
        ["#3A1C71", "#FFAF7B"], // dusk
    ]

    static let symbols: [String] = [
        "music.note", "headphones", "heart.fill", "star.fill", "flame.fill", "bolt.fill",
        "dumbbell.fill", "figure.run", "brain.head.profile", "laptopcomputer", "book.fill", "moon.stars.fill",
        "sun.max.fill", "cloud.rain.fill", "leaf.fill", "sparkles", "crown.fill", "pianokeys",
        "guitars.fill", "music.mic", "film.fill", "gamecontroller.fill", "play.rectangle.fill", "car.fill",
        "airplane", "cup.and.saucer.fill", "drop.fill", "snowflake", "waveform", "clock.fill",
    ]

    /// A sensible default for playlists the user hasn't customised, guessed
    /// from the name, so "Gym" gets a dumbbell and "Work" a brain out of the box.
    @MainActor static func automatic(for playlist: Playlist) -> PlaylistStyle {
        if CoverImages.exists(for: playlist.id) { return PlaylistStyle(kind: .image) }
        let name = playlist.name.lowercased()
        func symbol(_ s: String, _ g: Int) -> PlaylistStyle { PlaylistStyle(kind: .symbol, symbol: s, gradient: g) }

        if playlist.isFolder { return symbol("folder.fill", stableIndex(playlist.name)) }
        if name.contains("favourite") || name.contains("favorite") || name.contains("loved") { return symbol("heart.fill", 6) }
        if name.contains("gym") || name.contains("workout") || name.contains("sport") { return symbol("dumbbell.fill", 0) }
        if name.contains("work") || name.contains("focus") || name.contains("study") { return symbol("brain.head.profile", 3) }
        if name.contains("anime") || name.contains(" ost") { return symbol("sparkles", 9) }
        if name.contains("yt") || name.contains("video") { return symbol("play.rectangle.fill", 8) }
        if name.contains("best") || name.contains("top") { return symbol("crown.fill", 1) }
        if name.contains("sad") || name.contains("relax") || name.contains("slowed") { return symbol("cloud.rain.fill", 7) }
        if name.contains("piano") { return symbol("pianokeys", 10) }
        if name == "all songs" { return symbol("infinity", 5) }
        return PlaylistStyle(kind: .mosaic, gradient: stableIndex(playlist.name))
    }

    /// Hash that's stable across launches (Swift's `hashValue` isn't).
    static func stableIndex(_ text: String) -> Int {
        var h: UInt32 = 2_166_136_261
        for b in text.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int(h % UInt32(gradients.count))
    }
}

/// Cover images for playlists: `~/Library/Application Support/Flow/covers/<playlist ID>.jpg`.
/// Drop any square image there (or use Customise Cover → Choose Image…).
@MainActor
enum CoverImages {
    static let directory: URL = {
        let url = AppPaths.support.appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static var cache: [String: NSImage] = [:]

    static func url(for playlistID: String) -> URL { directory.appendingPathComponent("\(playlistID).jpg") }

    static func exists(for playlistID: String) -> Bool {
        cache[playlistID] != nil || FileManager.default.fileExists(atPath: url(for: playlistID).path)
    }

    static func image(for playlistID: String) -> NSImage? {
        if let image = cache[playlistID] { return image }
        guard let image = NSImage(contentsOf: url(for: playlistID)) else { return nil }
        cache[playlistID] = image
        return image
    }

    /// Copies an image in as a playlist's cover (downscaled to 600 px JPEG).
    static func set(_ source: URL, for playlistID: String) -> Bool {
        guard let image = NSImage(contentsOf: source),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let side = 600
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        // Centre-crop to a square.
        let w = CGFloat(cg.width), h = CGFloat(cg.height), scale = CGFloat(side) / min(w, h)
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: (CGFloat(side) - w * scale) / 2, y: (CGFloat(side) - h * scale) / 2,
                                    width: w * scale, height: h * scale))
        guard let out = context.makeImage() else { return false }
        let rep = NSBitmapImageRep(cgImage: out)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { return false }
        do { try data.write(to: url(for: playlistID), options: .atomic) } catch { return false }
        cache[playlistID] = nil
        return true
    }
}
