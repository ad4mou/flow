import Foundation

/// Reads the whole library from Music.app with a handful of bulk Apple Events.
///
/// JXA lets one Apple Event return a property for *every* track
/// (`tracks.name()`), which is ~100× faster than asking track by track. The
/// whole library (≈1,400 tracks + playlists) loads in about a second.
///
/// The script runs in a separate `osascript` process so it never blocks the
/// in-process AppleScript queue used for playback commands.
enum LibraryReader {
    static func read() async throws -> LibrarySnapshot {
        let output = try await runOSAScript(language: "JavaScript", source: script)
        let raw = try JSONDecoder().decode(RawLibrary.self, from: Data(output.utf8))
        return raw.snapshot()
    }

    // MARK: - JXA

    private static let script = #"""
    const Music = Application("Music");
    const lib = Music.libraryPlaylists[0].tracks;
    const fields = ["persistentID", "name", "artist", "album", "albumArtist", "duration",
                    "dateAdded", "favorited", "year", "genre", "playedCount"];
    const tracks = {};
    for (const f of fields) tracks[f] = lib[f]();

    const all = Music.playlists;
    const ids = all.persistentID(), names = all.name(), classes = all.class(), special = all.specialKind();
    const user = Music.userPlaylists;
    const smartByID = {};
    const userIDs = user.persistentID(), userSmart = user.smart();
    userIDs.forEach((id, i) => { smartByID[id] = userSmart[i]; });

    const playlists = ids.map((id, i) => {
        const p = all[i];
        let parent = null;
        try { parent = p.parent.persistentID(); } catch (e) {}
        let trackIDs = [];
        try { trackIDs = p.tracks.persistentID(); } catch (e) {}
        let kind = "user";
        if (classes[i] === "libraryPlaylist") kind = "library";
        else if (classes[i] === "folderPlaylist") kind = "folder";
        else if (smartByID[id]) kind = "smart";
        return { id, name: names[i], kind, specialKind: special[i], parent, trackIDs };
    });
    JSON.stringify({ tracks, playlists });
    """#

    // MARK: - Decoding

    /// Column-oriented JSON, exactly as JXA returns it.
    private struct RawLibrary: Decodable {
        struct Columns: Decodable {
            let persistentID: [String]
            let name: [String]
            let artist: [String]
            let album: [String]
            let albumArtist: [String]
            let duration: [Double?]
            let dateAdded: [String?]
            let favorited: [Bool]
            let year: [Int?]
            let genre: [String]
            let playedCount: [Int?]
        }

        struct RawPlaylist: Decodable {
            let id: String
            let name: String
            let kind: Playlist.Kind
            let specialKind: String
            let parent: String?
            let trackIDs: [String]
        }

        let tracks: Columns
        let playlists: [RawPlaylist]

        func snapshot() -> LibrarySnapshot {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let c = tracks
            let list = c.persistentID.indices.map { i in
                Track(
                    id: c.persistentID[i],
                    name: c.name[i],
                    artist: c.artist[i],
                    album: c.album[i],
                    albumArtist: c.albumArtist[i],
                    duration: c.duration[i] ?? 0,
                    dateAdded: c.dateAdded[i].flatMap(iso.date(from:)),
                    favorited: c.favorited[i],
                    year: c.year[i] ?? 0,
                    genre: c.genre[i],
                    playCount: c.playedCount[i] ?? 0
                )
            }
            let playlists = playlists.map {
                Playlist(id: $0.id, name: $0.name, kind: $0.kind, specialKind: $0.specialKind,
                         parentID: $0.parent, trackIDs: $0.trackIDs)
            }
            return LibrarySnapshot(tracks: list, playlists: playlists, fetchedAt: Date())
        }
    }
}

/// Runs a script with `/usr/bin/osascript` off the main thread and returns stdout.
func runOSAScript(language: String = "AppleScript", source: String) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", language, "-e", source]
            let stdout = Pipe(), stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            do {
                try process.run()
                // Read before waiting so a large output can't fill the pipe and deadlock.
                let out = stdout.fileHandleForReading.readDataToEndOfFile()
                let err = stderr.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    continuation.resume(returning: String(decoding: out, as: UTF8.self))
                } else {
                    let message = String(decoding: err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: ScriptRunner.ScriptError(message: message, number: Int(process.terminationStatus)))
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
