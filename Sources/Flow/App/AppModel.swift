import AppKit
import Observation
import SwiftUI

/// What's selected in the sidebar.
enum SidebarItem: Hashable {
    case library
    case playlist(String)
}

/// Short feedback shown over the window ("Added to Gym").
struct Toast: Equatable, Identifiable {
    let id = UUID()
    let symbol: String
    let message: String
}

/// The app's single source of truth: library, selection, player state,
/// settings, and the implementation of every shortcut action.
@MainActor
@Observable
final class AppModel {
    // MARK: Library

    private(set) var tracks: [Track] = []
    private(set) var tracksByID: [String: Track] = [:]
    private(set) var playlists: [Playlist] = []
    private(set) var playlistsByID: [String: Playlist] = [:]
    private var searchIndex = SearchIndex(tracks: [])
    private(set) var isRefreshing = false
    private(set) var lastError: String?
    private var lastRefresh = Date.distantPast

    // MARK: Selection & view state

    var sidebarSelection: SidebarItem? = .library {
        didSet { if oldValue != sidebarSelection { filterText = ""; trackSelection = []; recomputeVisible() } }
    }
    var trackSelection: Set<String> = []
    var filterText = "" { didSet { if oldValue != filterText { recomputeVisible() } } }
    var sortOrder: [KeyPathComparator<Track>] = [] { didSet { recomputeVisible() } }
    private(set) var visibleTracks: [Track] = []

    var isQuickSearchPresented = false
    var isFilterFocused = false
    var columnVisibility: NavigationSplitViewVisibility = .all
    /// Set to scroll the track list to a row; the view clears it.
    var scrollTarget: String?
    private(set) var toast: Toast?

    // MARK: Player

    private(set) var player = PlayerState()
    private(set) var artwork: NSImage?
    private let artworkCache = ArtworkCache()

    // MARK: Settings & keys

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            keyboard.update(settings: settings)
            hotKeys.update(settings: settings)
            if settings.hiddenPlaylists != oldValue.hiddenPlaylists { rebuildSidebar() }
        }
    }

    @ObservationIgnored private lazy var keyboard = KeyboardRouter { [weak self] in self?.perform($0) }
    @ObservationIgnored private lazy var hotKeys = GlobalHotKeys { [weak self] in self?.perform($0) }
    /// Set by the app scene so global hot keys can reopen the window.
    @ObservationIgnored var openMainWindow: (() -> Void)?

    // MARK: Sidebar tree

    private(set) var sidebarRoots: [Playlist] = []
    private(set) var sidebarChildren: [String: [Playlist]] = [:]

    // MARK: Lifecycle

    init() {
        settings = AppSettings.load()
        if let cached = LibraryCache.load() { apply(cached) }
    }

    func start() {
        keyboard.update(settings: settings)
        keyboard.start()
        hotKeys.update(settings: settings)

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshPlayer() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.refreshPlayer()
                if Date().timeIntervalSince(self.lastRefresh) > 120 { await self.refreshLibrary() }
            }
        }

        Task {
            Log.music.debug("Startup: launching Music if needed")
            await MusicController.launchHiddenIfNeeded()
            Log.music.debug("Startup: reading player state")
            await refreshPlayer()
            Log.music.debug("Startup: reading library")
            await refreshLibrary()
        }
        // Volume and shuffle changes made in Music don't post notifications; poll gently.
        Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                await refreshPlayer()
            }
        }
    }

    /// Lets a shortcut recorder receive raw key events instead of the router.
    /// Global hot keys are paused meanwhile so they can be recorded too.
    func setKeyCapture(_ handler: ((NSEvent) -> Bool)?) {
        keyboard.captureHandler = handler
        if handler == nil { hotKeys.update(settings: settings) } else { hotKeys.unregisterAll() }
    }

    var failedGlobalShortcuts: [ShortcutAction] { hotKeys.failed }

    // MARK: Library loading

    func refreshLibrary() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let snapshot = try await LibraryReader.read()
            apply(snapshot)
            Log.music.notice("Library loaded: \(snapshot.tracks.count) tracks, \(snapshot.playlists.count) playlists")
            lastRefresh = Date()
            lastError = nil
            Task.detached(priority: .utility) { LibraryCache.save(snapshot) }
        } catch {
            lastError = "Couldn't read the Music library: \(error.localizedDescription)"
            Log.music.error("Library refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        tracks = snapshot.tracks
        tracksByID = Dictionary(snapshot.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        playlists = snapshot.playlists
        playlistsByID = Dictionary(snapshot.playlists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        searchIndex = SearchIndex(tracks: snapshot.tracks)
        if case .playlist(let id) = sidebarSelection, playlistsByID[id] == nil { sidebarSelection = .library }
        rebuildSidebar()
        recomputeVisible()
    }

    private func rebuildSidebar() {
        let hidden = Set(settings.hiddenPlaylists)
        let shown = playlists.filter {
            $0.kind != .library && $0.specialKind != "Music" && !hidden.contains($0.name)
        }
        let shownIDs = Set(shown.map(\.id))
        sidebarRoots = shown.filter { $0.parentID == nil || !shownIDs.contains($0.parentID!) }
        sidebarChildren = Dictionary(grouping: shown.filter { $0.parentID.map(shownIDs.contains) ?? false },
                                     by: { $0.parentID! })
    }

    // MARK: Derived data

    var selectedPlaylist: Playlist? {
        if case .playlist(let id) = sidebarSelection { return playlistsByID[id] }
        return nil
    }

    var selectionTitle: String { selectedPlaylist?.name ?? "Library" }

    func playlist(named name: String) -> Playlist? {
        playlists.first { $0.name == name && !$0.isFolder }
    }

    var currentTrack: Track? { player.trackID.flatMap { tracksByID[$0] } }

    private func recomputeVisible() {
        let base: [Track]
        if let playlist = selectedPlaylist {
            base = playlist.trackIDs.compactMap { tracksByID[$0] }
        } else {
            base = tracks
        }

        var result: [Track]
        let query = filterText.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            result = base
        } else {
            let allowed = Set(base.map(\.id))
            result = searchIndex.search(query).filter(allowed.contains).compactMap { tracksByID[$0] }
        }
        if !sortOrder.isEmpty { result.sort(using: sortOrder) }
        visibleTracks = result
    }

    /// Quick search: best matching tracks across the whole library.
    func searchLibrary(_ query: String, limit: Int = 50) -> [Track] {
        searchIndex.search(query, limit: limit).compactMap { tracksByID[$0] }
    }

    func searchPlaylists(_ query: String) -> [Playlist] {
        guard !query.isEmpty else { return [] }
        return playlists.filter { $0.kind != .library && SearchIndex.matches(query, $0.name) }
    }

    // MARK: Player state

    func refreshPlayer() async {
        let state: PlayerState
        do {
            state = try await MusicController.fetchState()
        } catch {
            Log.music.error("Player state failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        let trackChanged = state.trackID != player.trackID
        // Skip no-op updates: every write re-renders views that read `player`.
        var comparable = state
        comparable.position = player.position
        comparable.positionDate = player.positionDate
        let drift = abs(state.position - player.currentPosition(at: state.positionDate))
        if comparable != player || drift > 1.5 { player = state }
        if let id = state.trackID, var track = tracksByID[id], track.favorited != state.favorited {
            track.favorited = state.favorited
            replaceTrack(track)
        }
        if trackChanged { await loadArtwork() }
    }

    private func loadArtwork() async {
        guard player.trackID != nil else { artwork = nil; return }
        let key = currentTrack?.artworkKey ?? "\(player.artist)—\(player.album)"
        let requestedFor = player.trackID
        let image = await artworkCache.artworkForCurrentTrack(key: key)
        if player.trackID == requestedFor { artwork = image }
    }

    // MARK: Actions

    func perform(_ action: ShortcutAction) {
        Task { await run(action) }
    }

    private func run(_ action: ShortcutAction) async {
        switch action {
        case .playPause:
            player.status = player.isPlaying ? .paused : .playing
            await command { try await MusicController.playPause() }
        case .nextTrack:
            await command { try await MusicController.next() }
        case .previousTrack:
            await command { try await MusicController.previous() }
        case .seekForward:
            await command { try await MusicController.seek(by: 10) }
        case .seekBackward:
            await command { try await MusicController.seek(by: -10) }
        case .volumeUp:
            await setVolume(player.volume + 5)
        case .volumeDown:
            await setVolume(player.volume - 5)
        case .toggleShuffle:
            let enabled = !player.shuffle
            player.shuffle = enabled
            showToast(enabled ? "shuffle" : "arrow.right", enabled ? "Shuffle On" : "Shuffle Off")
            await command { try await MusicController.setShuffle(enabled) }
        case .cycleRepeat:
            let next: PlayerState.Repeat = switch player.repeatMode {
            case .off: .all
            case .all: .one
            case .one: .off
            }
            player.repeatMode = next
            showToast(next == .one ? "repeat.1" : "repeat", "Repeat \(next.rawValue.capitalized)")
            await command { try await MusicController.setRepeat(next) }
        case .shuffleMainPlaylist:
            await shufflePlaylist(named: settings.mainPlaylist)
        case .toggleFavourite:
            await toggleFavourite()
        case .addToQuickPlaylist1:
            await addCurrentTrack(toPlaylistNamed: settings.quickPlaylist1)
        case .addToQuickPlaylist2:
            await addCurrentTrack(toPlaylistNamed: settings.quickPlaylist2)
        case .quickSearch:
            showWindow()
            isQuickSearchPresented = true
        case .filter:
            isFilterFocused = true
        case .jumpToCurrent:
            jumpToCurrentTrack()
        case .goToLibrary:
            sidebarSelection = .library
        case .goToMainPlaylist:
            if let p = playlist(named: settings.mainPlaylist) { sidebarSelection = .playlist(p.id) }
        case .goToFavourites:
            if let p = playlist(named: settings.favouritesPlaylist) { sidebarSelection = .playlist(p.id) }
        case .playSelection:
            if NSApp.keyWindow?.firstResponder is NSOutlineView, let playlist = selectedPlaylist {
                await play(playlist: playlist, shuffled: false)
            } else if let id = visibleTracks.first(where: { trackSelection.contains($0.id) })?.id {
                await play(trackID: id)
            }
        case .refreshLibrary:
            showToast("arrow.clockwise", "Refreshing Library…")
            await refreshLibrary()
        case .toggleSidebar:
            withAnimation { columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly }
        case .showWindow:
            showWindow()
        }
    }

    /// Plays a track in the context of the current sidebar selection.
    func play(trackID: String) async {
        let contextID: String? = selectedPlaylist.flatMap { $0.isFolder ? nil : $0.id }
        await command { try await MusicController.play(trackID: trackID, in: contextID) }
    }

    /// Plays a track from the whole library (used by quick search).
    func playFromLibrary(trackID: String) async {
        await command { try await MusicController.play(trackID: trackID, in: nil) }
    }

    func play(playlist: Playlist, shuffled: Bool) async {
        if shuffled { showToast("shuffle", "Shuffling \(playlist.name)") }
        await command { try await MusicController.play(playlistID: playlist.id, shuffled: shuffled) }
    }

    func shufflePlaylist(named name: String) async {
        guard let playlist = playlist(named: name) else {
            showToast("exclamationmark.triangle", "No playlist named “\(name)”")
            return
        }
        await play(playlist: playlist, shuffled: true)
    }

    func setVolume(_ volume: Int) async {
        let clamped = max(0, min(100, volume))
        player.volume = clamped
        showToast(clamped == 0 ? "speaker.slash" : "speaker.wave.2", "Volume \(clamped)%")
        await command(refresh: false) { try await MusicController.setVolume(clamped) }
    }

    func seek(to seconds: Double) async {
        player.position = seconds
        player.positionDate = Date()
        await command { try await MusicController.seek(to: seconds) }
    }

    func toggleFavourite() async {
        guard player.trackID != nil else { return showToast("exclamationmark.triangle", "Nothing is playing") }
        do {
            let favourited = try await MusicController.toggleFavourite()
            player.favorited = favourited
            if let id = player.trackID, var track = tracksByID[id] {
                track.favorited = favourited
                replaceTrack(track)
                updateFavouritesPlaylist(trackID: id, favourited: favourited)
            }
            showToast(favourited ? "star.fill" : "star", favourited ? "Favourited" : "Removed from Favourites")
        } catch {
            showError(error)
        }
    }

    func addCurrentTrack(toPlaylistNamed name: String) async {
        guard player.trackID != nil else { return showToast("exclamationmark.triangle", "Nothing is playing") }
        guard let playlist = playlist(named: name), playlist.isEditable else {
            return showToast("exclamationmark.triangle", "No editable playlist named “\(name)”")
        }
        do {
            switch try await MusicController.addCurrentTrack(toPlaylist: playlist.id) {
            case .added:
                if let id = player.trackID { appendTrack(id, toPlaylist: playlist.id) }
                showToast("plus.circle.fill", "Added to \(name)")
            case .alreadyThere:
                showToast("checkmark.circle", "Already in \(name)")
            }
        } catch {
            showError(error)
        }
    }

    func jumpToCurrentTrack() {
        guard let id = player.trackID else { return }
        // Prefer the playlist that's playing; otherwise fall back to the library.
        if let playlistID = player.playlistID, playlistsByID[playlistID] != nil,
           playlistsByID[playlistID]?.kind != .library {
            sidebarSelection = .playlist(playlistID)
        } else if !visibleTracks.contains(where: { $0.id == id }) {
            sidebarSelection = .library
        }
        filterText = ""
        trackSelection = [id]
        scrollTarget = id
    }

    func reveal(trackID: String) {
        Task { await command(refresh: false) { try await MusicController.reveal(trackID: trackID) } }
    }

    func showWindow() {
        NSApp.activate()
        if NSApp.windows.contains(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible }) {
            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
    }

    // MARK: Helpers

    private func command(refresh: Bool = true, _ body: () async throws -> Void) async {
        do {
            try await body()
            if refresh { await refreshPlayer() }
        } catch {
            showError(error)
            await refreshPlayer()
        }
    }

    private func replaceTrack(_ track: Track) {
        tracksByID[track.id] = track
        if let i = tracks.firstIndex(where: { $0.id == track.id }) { tracks[i] = track }
        if let i = visibleTracks.firstIndex(where: { $0.id == track.id }) { visibleTracks[i] = track }
    }

    private func appendTrack(_ trackID: String, toPlaylist playlistID: String) {
        guard var playlist = playlistsByID[playlistID] else { return }
        playlist.trackIDs.append(trackID)
        updatePlaylist(playlist)
    }

    private func updateFavouritesPlaylist(trackID: String, favourited: Bool) {
        guard var playlist = playlist(named: settings.favouritesPlaylist) else { return }
        if favourited {
            if !playlist.trackIDs.contains(trackID) { playlist.trackIDs.append(trackID) }
        } else {
            playlist.trackIDs.removeAll { $0 == trackID }
        }
        updatePlaylist(playlist)
    }

    private func updatePlaylist(_ playlist: Playlist) {
        playlistsByID[playlist.id] = playlist
        if let i = playlists.firstIndex(where: { $0.id == playlist.id }) { playlists[i] = playlist }
        rebuildSidebar()
        if selectedPlaylist?.id == playlist.id { recomputeVisible() }
    }

    func showToast(_ symbol: String, _ message: String) {
        let toast = Toast(symbol: symbol, message: message)
        self.toast = toast
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if self.toast?.id == toast.id { self.toast = nil }
        }
    }

    private func showError(_ error: Error) {
        showToast("exclamationmark.triangle", error.localizedDescription)
    }
}
