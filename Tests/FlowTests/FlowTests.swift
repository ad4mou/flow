import AppKit
import SwiftUI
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

    @Test func findsFullTitlesWithFeat() {
        let index = SearchIndex(tracks: [track("1", "Paradise (Theme Song) [feat. Guest]", "Band")])
        #expect(index.search("Paradise (Theme Song) [feat. Guest] Band") == ["1"])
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
/// Runs against your own library (Flow's cache) if there is one.
@Suite struct RealLibrarySearchTests {
    static let snapshot: LibrarySnapshot? = LibraryCache.load()

    @Test(.enabled(if: snapshot?.tracks.isEmpty == false)) func findsSongsByTitleAndArtist() throws {
        let tracks = try #require(Self.snapshot).tracks
        let index = SearchIndex(tracks: tracks)
        for track in tracks.prefix(20) where !track.artist.isEmpty && track.name.contains(where: \.isLetter) {
            #expect(index.search("\(track.name) \(track.artist)").contains(track.id), "\(track.name)")
        }
    }
}

@Suite struct SettingsTests {
    @Test func missingFieldsFallBackToDefaults() throws {
        let json = #"{ "quickPlaylist1": "Run" }"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.quickPlaylist1 == "Run")
        #expect(settings.mainPlaylist.isEmpty)
        #expect(settings.binding(for: .playPause).app == KeyCombo("space"))
    }

    @Test func onlySearchAndMiniPlayerAreGlobalByDefault() {
        let global = ShortcutAction.defaultBindings.filter { $0.value.global != nil }.keys
        #expect(Set(global) == [.quickSearch, .toggleFloatingPlayer])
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

@Suite struct QueueGuardTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func state(_ id: String?, _ status: PlayerState.Status, at position: Double, after seconds: Double) -> PlayerState {
        var s = PlayerState()
        s.trackID = id
        s.status = status
        s.position = position
        s.duration = 200
        s.positionDate = t0.addingTimeInterval(seconds)
        return s
    }

    private func decide(_ previous: PlayerState, _ now: PlayerState, waiting: Double? = nil,
                        library: Bool = false, inMusic: Bool = false) -> QueueGuard.Decision {
        QueueGuard.decide(previous: previous, now: now, currentID: "mine", waitingFor: waiting,
                          isInLibrary: library, isMusicFrontmost: inMusic)
    }

    @Test func autoplayAtTheEndOfASongContinuesTheQueue() {
        let previous = state("mine", .playing, at: 196, after: 0)
        // Even if it's a library song, or Music is in front.
        #expect(decide(previous, state("other", .playing, at: 1, after: 5)) == .advance)
        #expect(decide(previous, state("other", .playing, at: 1, after: 5), library: true, inMusic: true) == .advance)
        // Suggested songs may have no readable ID.
        #expect(decide(previous, state(nil, .playing, at: 0, after: 5)) == .advance)
    }

    @Test func choosingASongInMusicDropsTheQueue() {
        let previous = state("mine", .playing, at: 60, after: 0)
        #expect(decide(previous, state("other", .playing, at: 1, after: 5), library: true) == .abandon)
        #expect(decide(previous, state("other", .playing, at: 1, after: 5), inMusic: true) == .abandon)
    }

    @Test func headsetNextMidSongContinuesTheQueue() {
        #expect(decide(state("mine", .playing, at: 60, after: 0), state("other", .playing, at: 1, after: 5)) == .advance)
    }

    @Test func slowStartKeepsTheQueue() {
        let previous = state("mine", .playing, at: 0, after: 0)
        #expect(decide(previous, state("old", .playing, at: 199, after: 5), waiting: 5, library: true) == .keep)
        #expect(decide(previous, state("old", .playing, at: 199, after: 16), waiting: 16, library: true) == .advance)
    }

    @Test func stoppingAndPausing() {
        #expect(decide(state("mine", .playing, at: 199, after: 0), state(nil, .stopped, at: 0, after: 1)) == .advance)
        #expect(decide(state("mine", .paused, at: 60, after: 0), state(nil, .stopped, at: 0, after: 1)) == .keep)
        #expect(decide(state("mine", .playing, at: 60, after: 0), state("mine", .paused, at: 61, after: 1)) == .keep)
    }
}

@Suite struct MiniPlayerTests {
    let size = NSSize(width: 340, height: 92)
    let laptop = NSRect(x: 0, y: 0, width: 1512, height: 949)
    let display = NSRect(x: 1512, y: -100, width: 1920, height: 1050)

    @Test func startsAtTheBottomRight() {
        #expect(PanelPlacement().origin(size: size, in: laptop) == NSPoint(x: 1152, y: 20))
        #expect(PanelPlacement().origin(size: size, in: display) == NSPoint(x: 3072, y: -80))
    }

    @Test func keepsItsCornerOnAnotherScreen() {
        let frame = NSRect(origin: NSPoint(x: 30, y: 949 - 92 - 40), size: size)
        let placement = PanelPlacement(frame: frame, in: laptop)
        #expect(placement.origin(size: size, in: laptop) == frame.origin)
        #expect(placement.origin(size: size, in: display) == NSPoint(x: 1542, y: 950 - 92 - 40))
    }

    @Test func neverLandsOffScreen() {
        let placement = PanelPlacement(frame: NSRect(origin: NSPoint(x: 1400, y: -50), size: size), in: laptop)
        #expect(placement.origin(size: size, in: laptop) == NSPoint(x: 1172, y: 0))
    }

    /// Drags the real mini player by its title with mouse events.
    @MainActor @Test func draggingTheTitleMovesThePlayer() async throws {
        _ = NSApplication.shared
        var saved = 0
        let panel = FloatingPanel(size: size, movable: false)
        let dragger = PanelDragger()
        dragger.panel = panel
        dragger.onEnd = { _ in saved += 1 }
        panel.contentView = NSHostingView(rootView: FloatingPlayerView(model: AppModel(), dragger: dragger))
        panel.setFrameOrigin(NSPoint(x: 100, y: 100))
        panel.alphaValue = 0.01
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200))

        // The title and the gaps drag; the cover and the buttons don't.
        func drags(_ x: CGFloat, _ y: CGFloat) -> Bool {
            panel.contentView?.hitTest(NSPoint(x: x, y: size.height - y)) is PanelDragArea.Area
        }
        #expect(drags(110, 25), "title")
        #expect(drags(280, 25), "beside the title")
        #expect(drags(5, 46), "edge")
        #expect(!drags(46, 46), "cover")
        #expect(!drags(98, 65), "previous button")

        func send(_ type: NSEvent.EventType, _ p: NSPoint) throws {
            dragger.mouse = { p }
            let local = NSPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY)
            panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: local, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)))
        }
        // A click alone neither moves it nor saves a position.
        let start = panel.frame.origin
        let grab = NSPoint(x: start.x + 110, y: start.y + size.height - 25)
        try send(.leftMouseDown, grab)
        try send(.leftMouseUp, grab)
        #expect(panel.frame.origin == start && saved == 0)

        try send(.leftMouseDown, grab)
        for step in 1...10 {
            try send(.leftMouseDragged, NSPoint(x: grab.x + CGFloat(step * 20), y: grab.y + CGFloat(step * 5)))
        }
        try send(.leftMouseUp, NSPoint(x: grab.x + 200, y: grab.y + 50))
        #expect(panel.frame.origin == NSPoint(x: start.x + 200, y: start.y + 50))
        #expect(saved == 1)
    }
}
