import Foundation

/// Flow's own "Up Next" list, used when you start a specific song.
///
/// Why it exists: when a script tells Music to play one track, Music queues
/// only that track. Its "next track" then does nothing and playback stops when
/// the song ends. So Flow remembers the list the song was started from and
/// plays the following song itself when you press Next or the song finishes.
///
/// Flow uses it for everything it plays (songs, playlists, artists), so Up
/// Next is always known and can be shown, edited and skipped through.
struct PlaybackQueue: Equatable {
    /// Playlist the songs are played through (nil = library).
    var playlistID: String?
    /// Name shown in the UI ("Playing from Running").
    var sourceName: String
    var trackIDs: [String]
    var index: Int
    /// The list in its original order, for turning shuffle off again.
    private var original: [String]

    var currentID: String? { trackIDs.indices.contains(index) ? trackIDs[index] : nil }
    var upcoming: ArraySlice<String> { trackIDs.dropFirst(index + 1) }

    /// Builds a queue that starts at `trackID` and continues through `list`.
    /// With shuffle on, the rest of the list is shuffled after it.
    init(start trackID: String, list: [String], playlistID: String?, sourceName: String, shuffled: Bool) {
        self.playlistID = playlistID
        self.sourceName = sourceName
        original = list.isEmpty ? [trackID] : list
        if shuffled {
            trackIDs = [trackID] + list.filter { $0 != trackID }.shuffled()
            index = 0
        } else {
            trackIDs = list
            index = list.firstIndex(of: trackID) ?? 0
            if list.isEmpty { trackIDs = [trackID] }
        }
    }

    /// Advances and returns the next track, wrapping if `repeatAll`.
    mutating func advance(repeatAll: Bool) -> String? {
        if index + 1 < trackIDs.count {
            index += 1
        } else if repeatAll, !trackIDs.isEmpty {
            index = 0
        } else {
            return nil
        }
        return currentID
    }

    mutating func goBack() -> String? {
        guard index > 0 else { return nil }
        index -= 1
        return currentID
    }

    /// Reshuffles (or restores the order of) everything after the current song.
    mutating func setShuffled(_ shuffled: Bool) {
        guard let current = currentID else { return }
        if shuffled {
            trackIDs = Array(trackIDs.prefix(index + 1)) + upcoming.shuffled()
        } else {
            trackIDs = original
            index = original.firstIndex(of: current) ?? 0
        }
    }

    /// Inserts a song to play right after the current one.
    mutating func playNext(_ trackID: String) {
        trackIDs.insert(trackID, at: min(index + 1, trackIDs.count))
    }

    /// Removes the upcoming song at `offset` (0 = the next one).
    mutating func removeUpcoming(at offset: Int) {
        let position = index + 1 + offset
        guard trackIDs.indices.contains(position) else { return }
        trackIDs.remove(at: position)
    }

    /// Reorders upcoming songs; offsets count from the next song.
    mutating func moveUpcoming(from source: IndexSet, to destination: Int) {
        var upcoming = Array(self.upcoming)
        let moving = source.map { upcoming[$0] }
        for offset in source.reversed() { upcoming.remove(at: offset) }
        let target = destination - source.filter { $0 < destination }.count
        upcoming.insert(contentsOf: moving, at: min(max(0, target), upcoming.count))
        trackIDs = Array(trackIDs.prefix(index + 1)) + upcoming
    }

    /// Drops everything after the current song.
    mutating func clearUpcoming() {
        trackIDs = Array(trackIDs.prefix(index + 1))
    }
}
