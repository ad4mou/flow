import AppKit

/// Every command Flow sends to Music.app. Each one is a short AppleScript run
/// in-process by `ScriptRunner`.
///
/// Notes on Music's scripting quirks this works around:
/// - The favourite property is `favorited` (`loved` throws on this macOS).
/// - The "Favourite Songs" smart playlist sometimes ignores a scripted
///   `favorited = true`; setting false then true again makes it refresh.
/// - `user playlist "X"` can match a folder, so playlists are always
///   addressed by persistent ID, never by name.
enum MusicController {
    private static let runner = ScriptRunner.shared
    static let bundleID = "com.apple.Music"

    /// Field separator for multi-value results (ASCII unit separator).
    private static let separator = "\u{1F}"

    // MARK: Launching

    /// Starts Music.app hidden in the background if it isn't running yet.
    static func launchHiddenIfNeeded() async {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    // MARK: Transport

    static func playPause() async throws { try await tell("playpause") }
    static func stop() async throws { try await tell("stop") }
    static func next() async throws { try await tell("next track") }
    /// Restarts the current track, or goes back if already near its start.
    static func previous() async throws { try await tell("back track") }
    static func seek(by seconds: Double) async throws {
        try await tell("set player position to (player position + (\(Int(seconds))))")
    }
    static func seek(to seconds: Double) async throws {
        try await tell("set player position to \(Int(seconds))")
    }

    static func setVolume(_ volume: Int) async throws {
        try await tell("set sound volume to \(max(0, min(100, volume)))")
    }
    static func changeVolume(by delta: Int) async throws {
        try await tell("set sound volume to (sound volume + (\(delta)))")
    }

    static func setShuffle(_ enabled: Bool) async throws {
        try await tell("set shuffle enabled to \(enabled)")
    }
    static func setRepeat(_ mode: PlayerState.Repeat) async throws {
        try await tell("set song repeat to \(mode.rawValue)")
    }

    // MARK: Playing things

    /// Plays one track, found via `playlistID` (nil = the whole library).
    ///
    /// Music only queues *that one track* when a script plays a track: "next
    /// track" does nothing and playback stops at its end. Flow therefore keeps
    /// its own queue for this case (see `PlaybackQueue`).
    static func play(trackID: String, in playlistID: String?) async throws {
        try await tell("""
            set p to \(playlistReference(playlistID))
            play (first track of p whose persistent ID is \(trackID.appleScriptQuoted))
            """)
    }

    /// Starts a playlist from the top, or at a random track with shuffle on.
    static func play(playlistID: String, shuffled: Bool) async throws {
        try await tell("""
            set shuffle enabled to \(shuffled)
            play \(playlistReference(playlistID))
            """)
    }

    // MARK: Library edits

    /// Toggles (or sets) `favorited` on the current track; returns the new value.
    @discardableResult
    static func toggleFavourite() async throws -> Bool {
        let result = try await tell("""
            set t to current track
            set newValue to not (favorited of t)
            if newValue then
                -- false → true nudges the "Favourite Songs" smart playlist to refresh.
                set favorited of t to false
            end if
            set favorited of t to newValue
            return newValue as text
            """)
        return result == "true"
    }

    /// Sets `favorited` on any track; returns the new value.
    @discardableResult
    static func setFavourite(_ favourited: Bool, trackID: String) async throws -> Bool {
        let result = try await tell("""
            set t to first track of library playlist 1 whose persistent ID is \(trackID.appleScriptQuoted)
            if \(favourited) then set favorited of t to false
            set favorited of t to \(favourited)
            return favorited of t as text
            """)
        return result == "true"
    }

    enum AddResult { case added, alreadyThere }

    /// Adds the current track to a user playlist unless it is already in it.
    static func addCurrentTrack(toPlaylist playlistID: String) async throws -> AddResult {
        let trackID = try await tell("return persistent ID of current track")
        return try await add(trackID: trackID, toPlaylist: playlistID)
    }

    /// Adds any library track to a user playlist unless it is already in it.
    static func add(trackID: String, toPlaylist playlistID: String) async throws -> AddResult {
        let result = try await tell("""
            set target to \(playlistReference(playlistID))
            set trackID to \(trackID.appleScriptQuoted)
            if (count of (tracks of target whose persistent ID is trackID)) > 0 then return "exists"
            set libraryTrack to first track of library playlist 1 whose persistent ID is trackID
            duplicate libraryTrack to target
            return "added"
            """)
        return result == "exists" ? .alreadyThere : .added
    }

    // MARK: State

    static func fetchState() async throws -> PlayerState {
        let s = separator
        let result = try await tell("""
            set playerStatus to player state as text
            set volumeText to sound volume as text
            set shuffleText to shuffle enabled as text
            set repeatText to song repeat as text
            set info to ""
            set playlistID to ""
            if playerStatus is not "stopped" then
                try
                    set t to current track
                    set info to (persistent ID of t) & "\(s)" & (name of t) & "\(s)" & (artist of t) & "\(s)" & (album of t) & "\(s)" & ((round ((duration of t) * 1000)) as text) & "\(s)" & ((round (player position * 1000)) as text) & "\(s)" & (favorited of t as text)
                end try
                try
                    set playlistID to persistent ID of current playlist
                end try
            end if
            return playerStatus & "\(s)" & volumeText & "\(s)" & shuffleText & "\(s)" & repeatText & "\(s)" & playlistID & "\(s)" & info
            """)
        return parseState(result)
    }

    private static func parseState(_ text: String) -> PlayerState {
        let f = text.components(separatedBy: separator)
        var state = PlayerState()
        guard f.count >= 5 else { return state }
        state.status = PlayerState.Status(rawValue: f[0]) ?? .stopped
        state.volume = Int(f[1]) ?? 50
        state.shuffle = f[2] == "true"
        state.repeatMode = PlayerState.Repeat(rawValue: f[3]) ?? .off
        state.playlistID = f[4].isEmpty ? nil : f[4]
        if f.count >= 12 {
            state.trackID = f[5]
            state.name = f[6]
            state.artist = f[7]
            state.album = f[8]
            state.duration = (Double(f[9]) ?? 0) / 1000
            state.position = (Double(f[10]) ?? 0) / 1000
            state.favorited = f[11] == "true"
        }
        state.positionDate = Date()
        return state
    }

    /// Raw image data of the current track's first artwork, if any.
    static func currentArtwork() async throws -> Data? {
        try await runner.runData("""
            tell application "Music"
                if (count of artworks of current track) is 0 then return missing value
                return data of artwork 1 of current track
            end tell
            """)
    }

    /// Raw image data of any track's first artwork, if any.
    static func artworkData(trackID: String) async throws -> Data? {
        try await runner.runData("""
            tell application "Music"
                set t to first track of library playlist 1 whose persistent ID is \(trackID.appleScriptQuoted)
                if (count of artworks of t) is 0 then return missing value
                return data of artwork 1 of t
            end tell
            """)
    }

    /// Shows the given track in Music.app.
    static func reveal(trackID: String) async throws {
        try await tell("""
            reveal (first track of library playlist 1 whose persistent ID is \(trackID.appleScriptQuoted))
            activate
            """)
    }

    // MARK: Helpers

    private static func playlistReference(_ playlistID: String?) -> String {
        guard let playlistID else { return "library playlist 1" }
        return "(first playlist whose persistent ID is \(playlistID.appleScriptQuoted))"
    }

    @discardableResult
    private static func tell(_ body: String) async throws -> String {
        try await runner.run("tell application \"Music\"\n\(body)\nend tell")
    }
}
