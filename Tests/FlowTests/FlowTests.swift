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
