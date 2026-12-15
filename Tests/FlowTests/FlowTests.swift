import Foundation
import Testing
@testable import Flow

private func track(_ id: String, _ name: String, _ artist: String, _ album: String = "") -> Track {
    Track(id: id, name: name, artist: artist, album: album, albumArtist: artist, duration: 200,
          dateAdded: nil, favorited: false, year: 0, genre: "", playCount: 0)
}

@Suite struct SearchTests {
    let index = SearchIndex(tracks: [
        track("1", "Sweater Weather", "The Neighbourhood", "I Love You."),
        track("2", "Au DD", "PNL", "Deux frères"),
        track("3", "Éclair", "Nekfeu", "Feu"),
        track("4", "Afraid", "The Neighbourhood", "I Love You."),
    ])

    @Test func caseAndAccentInsensitive() {
        #expect(index.search("pnl") == ["2"])
        #expect(index.search("eclair") == ["3"])
        #expect(index.search("FRERES") == ["2"])
    }

    @Test func titleMatchesRankFirst() {
        #expect(index.search("afraid neighbourhood").first == "4")
    }

    @Test func fuzzySubsequence() {
        #expect(Set(index.search("nbhd")) == ["1", "4"])
    }

    @Test func everyWordMustMatch() {
        #expect(index.search("sweater nekfeu").isEmpty)
    }

    @Test func toleratesTypos() {
        let index = SearchIndex(tracks: [track("1", "Lesley", "Dave", "We're All Alone in This Together"),
                                         track("2", "Sweater Weather", "The Neighbourhood")])
        #expect(index.search("leslie").first == "1")
        #expect(index.search("neighborhood") == ["2"])
        #expect(index.search("sweatr") == ["2"])
    }

    @Test func findsIndividualAndFeaturedArtists() {
        let index = SearchIndex(tracks: [
            track("1", "Nekketsu (feat. Crystal Kay)", "Some Artist"),
            track("2", "Song", "Dave & Central Cee"),
            track("3", "Other", "Dave"),
        ])
        #expect(index.searchArtists("dave").first?.trackIDs == ["2", "3"])
        #expect(index.searchArtists("central").first?.name == "Central Cee")
        #expect(index.searchArtists("crystal kay").first?.trackIDs == ["1"])
    }
}

/// Runs against the real library cache when present (skipped on other machines).
@Suite struct RealLibrarySearchTests {
    static let snapshot: LibrarySnapshot? = LibraryCache.load()

    @Test(.enabled(if: snapshot != nil)) func realQueries() throws {
        let snapshot = try #require(Self.snapshot)
        let index = SearchIndex(tracks: snapshot.tracks)
        let byID = Dictionary(snapshot.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func top(_ q: String) -> String { index.search(q, limit: 1).first.flatMap { byID[$0]?.name } ?? "—" }

        let start = Date()
        for q in ["leslie", "lesley dave", "dave", "pnl", "nekfeu", "neighborhood", "sweater", "bleach"] {
            let artists = index.searchArtists(q, limit: 3).map { "\($0.name) (\($0.trackIDs.count))" }
            print("[\(q)] top song: \(top(q)) | artists: \(artists)")
        }
        print("8 queries in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        #expect(top("leslie").localizedCaseInsensitiveContains("lesley"))
    }
}

@Suite struct SettingsTests {
    @Test func missingFieldsFallBackToDefaults() throws {
        let json = #"{ "quickPlaylist1": "Run" }"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.quickPlaylist1 == "Run")
        #expect(settings.mainPlaylist == "All Songs")
        #expect(settings.binding(for: .playPause).app == KeyCombo("space"))
    }

    @Test func comboDisplay() {
        #expect(KeyCombo("l", command: true).displayString == "⌘L")
        #expect(KeyCombo("space", option: true, control: true).displayString == "⌃⌥Space")
    }
}

@Suite struct QueueTests {
    @Test func startsAtChosenSongAndAdvances() {
        var q = PlaybackQueue(start: "b", list: ["a", "b", "c"], playlistID: "P", sourceName: "Gym", shuffled: false)
        #expect(q.currentID == "b")
        #expect(q.advance(repeatAll: false) == "c")
        #expect(q.advance(repeatAll: false) == nil)
        #expect(q.advance(repeatAll: true) == "a")
    }

    @Test func shuffledKeepsChosenSongFirstAndEverySong() {
        let list = (0..<50).map(String.init)
        let q = PlaybackQueue(start: "7", list: list, playlistID: nil, sourceName: "Songs", shuffled: true)
        #expect(q.currentID == "7")
        #expect(Set(q.trackIDs) == Set(list))
        #expect(q.trackIDs.count == list.count)
    }

    @Test func unshuffleRestoresOrderAtCurrentSong() {
        var q = PlaybackQueue(start: "c", list: ["a", "b", "c", "d"], playlistID: nil, sourceName: "", shuffled: true)
        q.setShuffled(false)
        #expect(q.trackIDs == ["a", "b", "c", "d"])
        #expect(q.currentID == "c")
    }

    @Test func playNextInsertsAfterCurrent() {
        var q = PlaybackQueue(start: "a", list: ["a", "b"], playlistID: nil, sourceName: "", shuffled: false)
        q.playNext("z")
        #expect(q.advance(repeatAll: false) == "z")
        #expect(q.goBack() == "a")
    }
}
