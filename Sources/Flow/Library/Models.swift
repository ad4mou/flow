import Foundation

/// A track in the Music library. `id` is Music's persistent ID (16 hex chars),
/// which is stable across launches.
struct Track: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var artist: String
    var album: String
    var albumArtist: String
    var duration: Double
    var dateAdded: Date?
    var favorited: Bool
    var year: Int
    var genre: String
    var playCount: Int

    /// Key that groups tracks sharing the same cover art.
    var artworkKey: String {
        let owner = albumArtist.isEmpty ? artist : albumArtist
        return album.isEmpty ? "track-\(id)" : "\(owner)—\(album)"
    }
}

struct Playlist: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case library, folder, user, smart
    }

    let id: String
    var name: String
    var kind: Kind
    /// Music's `special kind` ("none", "folder", "Library", "Music", …).
    var specialKind: String
    var parentID: String?
    var trackIDs: [String]

    var isFolder: Bool { kind == .folder }
    /// Only plain user playlists accept new tracks.
    var isEditable: Bool { kind == .user }

    var symbol: String {
        switch kind {
        case .library: "music.note.list"
        case .folder: "folder"
        case .smart: name == "Favourite Songs" || name == "Favorite Songs" ? "star" : "gearshape"
        case .user: "music.note.list"
        }
    }
}

/// A snapshot of the library, as read from Music.app and cached on disk.
struct LibrarySnapshot: Codable, Sendable {
    var tracks: [Track]
    var playlists: [Playlist]
    var fetchedAt: Date

    static let empty = LibrarySnapshot(tracks: [], playlists: [], fetchedAt: .distantPast)
}

/// The current player state, as reported by Music.app.
struct PlayerState: Equatable, Sendable {
    enum Status: String, Sendable { case playing, paused, stopped }
    enum Repeat: String, Sendable { case off, one, all }

    var status: Status = .stopped
    var trackID: String?
    var name = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var position: Double = 0
    var favorited = false
    var volume = 50
    var shuffle = false
    var repeatMode: Repeat = .off
    var playlistID: String?
    /// When `position` was read, so the UI can interpolate without polling.
    var positionDate = Date()

    var isPlaying: Bool { status == .playing }

    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return position }
        return min(duration, position + date.timeIntervalSince(positionDate))
    }
}
