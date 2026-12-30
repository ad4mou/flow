import AppKit
import Observation
import SwiftUI

/// Where the main area is.
enum Route: Hashable {
    case home
    case songs
    case playlist(String)
    /// All songs by (or featuring) an artist.
    case artist(String)
}

/// Short feedback shown over the window ("Added to Gym").
struct Toast: Equatable, Identifiable {
    let id = UUID()
    let symbol: String
    let message: String
}

/// The app's single source of truth: library, navigation, player state,
/// theme, settings, and the implementation of every shortcut action.
@MainActor
@Observable
final class AppModel {
    // MARK: Library

    private(set) var tracks: [Track] = []
    private(set) var tracksByID: [String: Track] = [:]
    private(set) var playlists: [Playlist] = []
    private(set) var playlistsByID: [String: Playlist] = [:]
    @ObservationIgnored private var searchIndex = SearchIndex(tracks: [])
    private(set) var isRefreshing = false
    private(set) var lastError: String?
    @ObservationIgnored private var lastRefresh = Date.distantPast

    // MARK: Navigation & list state

    var route: Route = .home {
        didSet {
            guard oldValue != route else { return }
            filterText = ""
            selectedTrackID = nil
            recomputeVisible()
        }
    }
    var selectedTrackID: String?
    var filterText = "" { didSet { if oldValue != filterText { recomputeVisible() } } }
    var sort: TrackSort = .playlistOrder { didSet { if oldValue != sort { recomputeVisible() } } }
    private(set) var visibleTracks: [Track] = []

    /// The search bar. Inside Flow it opens in the main window; from another
    /// app (⌥K) it opens as a floating panel over that app.
    var isQuickSearchPresented = false {
        didSet {
            guard oldValue != isQuickSearchPresented else { return }
            if isQuickSearchPresented {
                quickSearchSession += 1
                if searchPlacement == .panel { searchPanel.show() }
            } else {
                if searchPlacement == .panel {
                    searchPanel.hide()
                    restoreMainWindowFocus()
                }
                quickSearchSeed = ""
                searchMode = .search
            }
        }
    }
    /// Where the search bar is shown (decided each time it opens).
    private(set) var searchPlacement = SearchPlacement.window
    /// The queue panel on the right of the main window (⌘U).
    var isQueueVisible = false
    /// Flow's main window, reported by the window itself (see `MainWindowReader`).
    @ObservationIgnored weak var mainWindow: NSWindow?
    /// Bumped each time the search panel opens, so it starts fresh.
    private(set) var quickSearchSession = 0
    /// Whether the panel shows search results or the queue (Tab switches).
    var searchMode: SearchMode = .search
    @ObservationIgnored private lazy var searchPanel = SearchPanelController(model: self)
    @ObservationIgnored private lazy var floatingPlayer = FloatingPlayerController(model: self)
    /// Text to start the quick search with (type-anywhere-to-search).
    var quickSearchSeed = ""
    var isNowPlayingPresented = false
    var isFilterFocused = false
    var isSidebarHidden = false
    /// Bumped when a playlist cover image changes, so covers redraw.
    var coverVersion = 0
    /// Set to scroll the track list to a row; the view clears it.
    var scrollTarget: String?
    private(set) var toast: Toast?

    // MARK: Player

    private(set) var player = PlayerState()
    /// Flow-managed queue (see `PlaybackQueue` for why).
    private(set) var queue: PlaybackQueue?
    /// When the queue's current song was requested; nil once Music plays it.
    @ObservationIgnored private var requestedAt: Date?
    /// Changes with every play request, so a late "next song" can tell it's outdated.
    @ObservationIgnored private var playRequest = 0
    /// Songs in a row that wouldn't play.
    @ObservationIgnored private var failedStarts = 0
    @ObservationIgnored let artworks = ArtworkStore()
    /// Art for the playing song (full size once loaded).
    private(set) var nowPlayingArtwork: Artwork?
    /// Which track `nowPlayingArtwork` belongs to. Compared against Music's
    /// state on every refresh: a play command sets `player.trackID` early, so
    /// "did the track change?" alone missed songs started from Flow.
    @ObservationIgnored private var artworkTrackID: String?
    @ObservationIgnored let artistImages = ArtistImageStore()
    /// Fires just before a queued song ends, to start the next one without a gap.
    @ObservationIgnored private var advanceTask: Task<Void, Never>?
    /// The last moments of a song: the timer must not be reset, nor Music kept busy.
    @ObservationIgnored private var isAdvancing = false
    /// Keeps macOS from slowing Flow's timers while it's in the background.
    @ObservationIgnored private var backgroundActivity: NSObjectProtocol?

    // MARK: Theme

    /// The colours everything is painted with right now.
    private(set) var palette = Palette.fallback

    // MARK: Settings & keys

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            keyboard.update(settings: settings)
            hotKeys.update(settings: settings)
            if settings.hiddenPlaylists != oldValue.hiddenPlaylists { rebuildSidebar() }
            if settings.theme != oldValue.theme { updatePalette() }
        }
    }

    @ObservationIgnored private lazy var keyboard = KeyboardRouter(
        perform: { [weak self] in self?.perform($0) },
        // Arrows and Return drive the song list only in the main window,
        // not in the search bar or the mini player.
        isListFocused: { [weak self] in
            guard let self else { return false }
            // Not on Home or under Now Playing (no list there), and not while
            // the queue panel's own list has the keyboard.
            return self.isMainWindowFocused && !self.isQuickSearchPresented
                && self.route != .home && !self.isNowPlayingPresented
                && !(NSApp.keyWindow?.firstResponder is NSTableView)
        },
        escape: { [weak self] in self?.handleEscape() ?? false },
        typeToSearch: { [weak self] text in
            guard let self, !self.isQuickSearchPresented else { return false }
            self.startQuickSearch(with: text)
            return true
        }
    )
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
        updatePalette()
    }

    func start() {
        backgroundActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Starting the next song on time")
        keyboard.update(settings: settings)
        keyboard.start()
        hotKeys.update(settings: settings)

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshPlayer() }
        }
        // Leaving Flow closes a search left open in its window, so the next
        // ⌥K opens a fresh one where you are.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isQuickSearchPresented, self.searchPlacement == .window else { return }
                self.isQuickSearchPresented = false
            }
        }
        // While Flow is hidden, ⌥K or ⌃A must only show their pop-up. Showing
        // any window unhides the whole app, so the main window is put away
        // as Flow hides (not after it reappears, which would flash it).
        NotificationCenter.default.addObserver(
            forName: NSApplication.willHideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.mainWindowVisibleBeforeHide = self.mainWindow?.isVisible ?? false
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didHideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.mainWindowVisibleBeforeHide else { return }
                self.mainWindow?.orderOut(nil)
                self.isMainWindowParked = true
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didUnhideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Unhidden by you (Raycast, ⌘-Tab…), not by a pop-up: bring it back.
                guard let self, self.isMainWindowParked,
                      Date().timeIntervalSince(FloatingPanel.unhidingForPanelAt) > 1 else { return }
                self.showWindow()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Brought to the front (e.g. Raycast) after a pop-up unhid Flow:
                // show the window that was put away.
                guard let self, self.isMainWindowParked,
                      !self.searchPanel.isVisible, !self.floatingPlayer.isVisible else { return }
                self.showWindow()
            }
            Task { @MainActor in
                guard let self else { return }
                await self.refreshPlayer()
                if Date().timeIntervalSince(self.lastRefresh) > 120 { await self.refreshLibrary() }
            }
        }

        Task {
            Log.music.debug("Startup: launching Music if needed")
            await MusicController.launchHiddenIfNeeded()
            await refreshPlayer()
            await refreshLibrary()
            artworks.prefetchAll(tracks)
        }
        // Volume and shuffle changes made in Music don't post notifications; poll gently.
        Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if !isAdvancing { await refreshPlayer() }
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
        computeHomeSections()
        if case .playlist(let id) = route, playlistsByID[id] == nil { route = .home }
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
        if case .playlist(let id) = route { return playlistsByID[id] }
        return nil
    }

    var routeTitle: String {
        switch route {
        case .home: "Home"
        case .songs: "Songs"
        case .playlist: selectedPlaylist?.name ?? "Playlist"
        case .artist(let name): name
        }
    }

    /// Name shown as "Playing from …" for songs started on this page.
    private var routeSourceName: String {
        switch route {
        case .home, .songs: "Songs"
        case .playlist: selectedPlaylist?.name ?? "Songs"
        case .artist(let name): name
        }
    }

    /// Track IDs by (or featuring) an artist.
    func trackIDs(byArtist name: String) -> [String] { searchIndex.tracks(byArtist: name) }

    /// Matching artists for quick search.
    func searchArtists(_ query: String, limit: Int = 4) -> [SearchIndex.ArtistHit] {
        searchIndex.searchArtists(query, limit: limit)
    }

    /// The main artist of a track ("Dave & Central Cee" → "Dave").
    func primaryArtist(of track: Track) -> String {
        SearchIndex.artistNames(of: track).first ?? track.artist
    }

    /// The artist's real photo (from Apple Music), loading on first use.
    func artistPhoto(_ name: String) -> ArtistPhoto {
        artistImages.photo(for: name, albums: {
            var seen = Set<String>()
            return self.searchIndex.tracks(byArtist: name)
                .compactMap { self.tracksByID[$0]?.album }
                .filter { seen.insert($0).inserted }
        }())
    }

    /// Handles `flow://` links, so Raycast, Alfred or Shortcuts can drive Flow:
    /// `flow://search?q=dave`, `flow://queue`, `flow://action/nextTrack`
    /// (any `ShortcutAction` name).
    func handle(url: URL) {
        guard url.scheme == "flow" else { return }
        Log.music.info("Opened link: \(url.host ?? "", privacy: .public)")
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        switch url.host {
        case "search":
            // Close any open search so it reopens with the new text.
            isQuickSearchPresented = false
            quickSearchSeed = parts?.queryItems?.first { $0.name == "q" }?.value ?? ""
            // Links come from Raycast/Alfred, i.e. from another app.
            openSearch(mode: .search, forcePanel: true)
        case "queue":
            perform(.showQueue)
        case "action":
            if let action = ShortcutAction(rawValue: url.lastPathComponent) { perform(action) }
        case "artist":
            if let name = parts?.queryItems?.first(where: { $0.name == "name" })?.value {
                showWindow()
                route = .artist(name)
            }
        default:
            showWindow()
        }
    }

    /// Opens the type-anywhere quick search with the typed text.
    func startQuickSearch(with text: String) {
        quickSearchSeed = text
        openSearch(mode: .search)
    }

    /// Opens the search bar: in the main window when you're using Flow,
    /// floating over the current app otherwise.
    func openSearch(mode: SearchMode, forcePanel: Bool = false) {
        let placement: SearchPlacement = isMainWindowFocused && !forcePanel ? .window : .panel
        // A search left open in a window you've since left would otherwise
        // swallow this request.
        if isQuickSearchPresented && (searchPlacement != placement || !isSearchOnScreen) {
            isQuickSearchPresented = false
        }
        searchMode = mode
        if isQuickSearchPresented { return }
        searchPlacement = placement
        isQuickSearchPresented = true
    }

    /// Whether the open search bar is actually where you're looking.
    private var isSearchOnScreen: Bool {
        searchPlacement == .panel || isMainWindowFocused
    }

    /// The main window was put away when Flow was hidden.
    @ObservationIgnored private var isMainWindowParked = false
    @ObservationIgnored private var mainWindowVisibleBeforeHide = false

    /// Set by RootView: a very small window shows just the player and queue.
    @ObservationIgnored var isCompactLayout = false

    /// Esc in the main window closes whatever is on top. Returns false if
    /// there was nothing to close.
    func handleEscape() -> Bool {
        if isQuickSearchPresented { isQuickSearchPresented = false; return true }
        if isNowPlayingPresented { isNowPlayingPresented = false; return true }
        if isQueueVisible { withAnimation(.snappy(duration: 0.25)) { isQueueVisible = false }; return true }
        return false
    }

    /// Whether you're working in Flow's main window right now.
    var isMainWindowFocused: Bool {
        guard NSApp.isActive, let mainWindow, mainWindow.isVisible,
              // Without a Dock icon, Flow can count as "active" (e.g. right
              // after a flow:// link) while its window sits behind other apps.
              mainWindow.occlusionState.contains(.visible) else { return false }
        // A sheet or popover of the main window counts; a floating panel doesn't.
        return NSApp.keyWindow === mainWindow || NSApp.keyWindow?.sheetParent === mainWindow
    }

    /// After a floating panel closes while Flow is in front, give the keyboard
    /// back to the main window, so shortcuts and clicks work straight away.
    func restoreMainWindowFocus() {
        guard NSApp.isActive, let mainWindow, mainWindow.isVisible, !mainWindow.isKeyWindow else { return }
        mainWindow.makeKeyAndOrderFront(nil)
    }

    func playlist(named name: String) -> Playlist? {
        playlists.first { $0.name == name && !$0.isFolder }
    }

    /// The chosen favourites playlist, or Music's own (spelled by region).
    var favouritesPlaylist: Playlist? {
        if !settings.favouritesPlaylist.isEmpty { return playlist(named: settings.favouritesPlaylist) }
        return playlist(named: "Favourite Songs") ?? playlist(named: "Favorite Songs")
    }

    private func open(_ playlist: Playlist?, name: String) {
        guard let playlist else {
            return showToast("exclamationmark.triangle", "No playlist named “\(name)”. Choose one in Settings.")
        }
        isNowPlayingPresented = false
        route = .playlist(playlist.id)
    }

    var currentTrack: Track? { player.trackID.flatMap { tracksByID[$0] } }

    func tracks(in playlist: Playlist) -> [Track] {
        playlist.trackIDs.compactMap { tracksByID[$0] }
    }

    /// The cover style for a playlist: the user's choice, or a smart default.
    func style(for playlist: Playlist) -> PlaylistStyle {
        settings.playlistStyles[playlist.id] ?? PlaylistStyle.automatic(for: playlist)
    }

    func setStyle(_ style: PlaylistStyle?, for playlist: Playlist) {
        settings.playlistStyles[playlist.id] = style
    }

    /// Songs added most recently, one per album (computed when the library loads).
    private(set) var recentlyAddedAlbums: [Track] = []
    /// Most played songs (computed when the library loads).
    private(set) var mostPlayed: [Track] = []
    /// The 20 newest songs (the search panel shows these before you type).
    private(set) var recentlyAddedTracks: [Track] = []

    private func computeHomeSections() {
        var seen = Set<String>()
        let newest = tracks.sorted { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
        recentlyAddedTracks = Array(newest.prefix(20))
        recentlyAddedAlbums = newest
            .filter { seen.insert($0.artworkKey).inserted }
            .prefix(18)
            .map { $0 }
        mostPlayed = Array(tracks.sorted { $0.playCount > $1.playCount }.prefix(8))
    }

    private func recomputeVisible() {
        let base: [Track]
        switch route {
        case .home: base = []
        case .songs: base = tracks
        case .playlist: base = selectedPlaylist.map(tracks(in:)) ?? []
        case .artist(let name): base = searchIndex.tracks(byArtist: name).compactMap { tracksByID[$0] }
        }

        var result: [Track]
        let query = filterText.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            result = base
        } else {
            let allowed = Set(base.map(\.id))
            result = searchIndex.search(query).filter(allowed.contains).compactMap { tracksByID[$0] }
        }
        sort.apply(to: &result)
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

    /// The playlist's name starts with (or is) what was typed, e.g. "work" → "Work".
    func isStrongPlaylistMatch(_ query: String, _ playlist: Playlist) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let q = fold(query.trimmingCharacters(in: .whitespaces))
        return !q.isEmpty && fold(playlist.name).hasPrefix(q)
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
        let previous = player

        // Skip no-op updates: every write re-renders views that read `player`.
        var comparable = state
        comparable.position = previous.position
        comparable.positionDate = previous.positionDate
        let drift = abs(state.position - previous.currentPosition(at: state.positionDate))
        if comparable != previous || drift > 1.5 { player = state }

        if let id = state.trackID, var track = tracksByID[id], track.favorited != state.favorited {
            track.favorited = state.favorited
            replaceTrack(track)
        }

        await continueQueueIfNeeded(previous: previous, now: state)
        if state.trackID != artworkTrackID { await loadNowPlayingArtwork() }
        scheduleAdvance()
    }

    /// Plays the next queued song when the current one ended, whether Music
    /// stopped or its Autoplay took over (see `QueueGuard`).
    private func continueQueueIfNeeded(previous: PlayerState, now: PlayerState) async {
        guard let queue else { return }
        if now.status != .stopped, now.trackID == queue.currentID {
            requestedAt = nil
            failedStarts = 0
            return
        }
        let decision = QueueGuard.decide(
            previous: previous, now: now, currentID: queue.currentID,
            waitingFor: requestedAt.map { Date().timeIntervalSince($0) },
            isInLibrary: now.trackID.map { tracksByID[$0] != nil } ?? false,
            isMusicFrontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier == MusicController.bundleID)
        switch decision {
        case .keep:
            break
        case .abandon:
            Log.music.notice("Queue dropped: another song was chosen in Music")
            self.queue = nil
        case .advance:
            Log.music.notice("Queue continues after Music \(now.isPlaying ? "started another song" : "stopped", privacy: .public)")
            if requestedAt != nil {
                await skipUnplayable()
            } else {
                await playFollowing(repeatMode: now.repeatMode)
            }
        }
    }

    /// Plays what comes after the current queued song (or repeats it).
    private func playFollowing(repeatMode: PlayerState.Repeat) async {
        guard var queue else { return }
        if repeatMode == .one, let id = queue.currentID {
            await playQueued(id, queue: queue)
        } else if let next = queue.advance(repeatAll: repeatMode == .all) {
            await playQueued(next, queue: queue)
        } else {
            // Stop, or Music's Autoplay would carry on with its own suggestions.
            showToast("stop.fill", "End of \(queue.sourceName)")
            self.queue = nil
            await command { try await MusicController.stop() }
        }
    }

    private func playQueued(_ trackID: String, queue: PlaybackQueue) async {
        self.queue = queue
        requestedAt = Date()
        playRequest += 1
        let request = playRequest
        player.trackID = trackID
        player.position = 0
        player.positionDate = Date()
        player.duration = tracksByID[trackID]?.duration ?? 0
        do {
            try await MusicController.play(trackID: trackID, in: queue.playlistID)
            await refreshPlayer()
        } catch {
            showError(error)
            if request == playRequest { await skipUnplayable() }
        }
    }

    /// The current queued song wouldn't play: try the next, but don't run
    /// through the whole queue if Music itself is the problem.
    private func skipUnplayable() async {
        failedStarts += 1
        guard failedStarts < 3, var next = queue, let id = next.advance(repeatAll: false) else {
            Log.music.error("Queue dropped: songs won't play")
            failedStarts = 0
            requestedAt = nil
            queue = nil
            return
        }
        await playQueued(id, queue: next)
    }

    private func loadNowPlayingArtwork() async {
        let track = currentTrack
        artworkTrackID = player.trackID
        guard let track else {
            nowPlayingArtwork = nil
            updatePalette()
            return
        }
        nowPlayingArtwork = artworks.artwork(for: track)
        updatePalette()
        let loaded = await artworks.loadFull(for: track)
        if player.trackID == track.id {
            nowPlayingArtwork = loaded
            updatePalette()
        }
    }

    /// Recomputes the palette from the theme (and the playing song's art).
    func updatePalette() {
        let theme = settings.theme
        let preset = ThemePreset.named(theme.presetID)
        var colors = preset.colors
        var accent = preset.accent

        if preset.isDynamic {
            let art = nowPlayingArtwork?.colors ?? []
            if art.count >= 3 {
                colors = art.map { $0.adjusted(saturation: 0.25...1, brightness: 0.2...0.95) }
                accent = (art.max { $0.hsb.s * $0.hsb.b < $1.hsb.s * $1.hsb.b } ?? accent).asAccent
            } else {
                colors = Palette.fallback.colors
            }
        }
        if let hex = theme.accentHex { accent = RGB(hex: hex) }
        let newPalette = Palette(colors: colors, accent: accent)
        if newPalette != palette { palette = newPalette }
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
            await next()
        case .previousTrack:
            await previous()
        case .seekForward:
            await command { try await MusicController.seek(by: 10) }
        case .seekBackward:
            await command { try await MusicController.seek(by: -10) }
        case .volumeUp:
            await setVolume(player.volume + 5)
        case .volumeDown:
            await setVolume(player.volume - 5)
        case .toggleShuffle:
            await setShuffle(!player.shuffle)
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
            await shuffleMainPlaylist()
        case .toggleFavourite:
            if let id = player.trackID { await toggleFavourite(trackID: id) }
            else { showToast("exclamationmark.triangle", "Nothing is playing") }
        case .addToQuickPlaylist1:
            await addCurrentTrack(toPlaylistNamed: settings.quickPlaylist1)
        case .addToQuickPlaylist2:
            await addCurrentTrack(toPlaylistNamed: settings.quickPlaylist2)
        case .quickSearch:
            if isQuickSearchPresented && searchMode == .search && isSearchOnScreen {
                isQuickSearchPresented = false
                return
            }
            openSearch(mode: .search)
        case .showQueue:
            if isMainWindowFocused {
                // In Flow: the queue panel in the window. (A small window
                // already shows the queue, so there's nothing to toggle.)
                isQuickSearchPresented = false
                guard !isCompactLayout else { return }
                let show = !isQueueVisible || isNowPlayingPresented
                isNowPlayingPresented = false
                withAnimation(.snappy(duration: 0.25)) { isQueueVisible = show }
            } else if isQuickSearchPresented && searchMode == .queue && isSearchOnScreen {
                isQuickSearchPresented = false
            } else {
                openSearch(mode: .queue)
            }
        case .toggleFloatingPlayer:
            floatingPlayer.toggle()
            if !floatingPlayer.isVisible { restoreMainWindowFocus() }
        case .filter:
            if route == .home { route = .songs }
            isFilterFocused = true
        case .jumpToCurrent:
            jumpToCurrentTrack()
        case .toggleNowPlaying:
            showWindow()
            isNowPlayingPresented.toggle()
        case .goHome:
            isNowPlayingPresented = false
            route = .home
        case .goToLibrary:
            isNowPlayingPresented = false
            route = .songs
        case .goToMainPlaylist:
            if settings.mainPlaylist.isEmpty {
                isNowPlayingPresented = false
                route = .songs
            } else {
                open(playlist(named: settings.mainPlaylist), name: settings.mainPlaylist)
            }
        case .goToFavourites:
            open(favouritesPlaylist, name: settings.favouritesPlaylistTitle)
        case .selectNextRow:
            moveSelection(by: 1)
        case .selectPreviousRow:
            moveSelection(by: -1)
        case .playSelection:
            if let id = selectedTrackID { await play(trackID: id) }
        case .refreshLibrary:
            showToast("arrow.clockwise", "Refreshing Library…")
            await refreshLibrary()
            artworks.prefetchAll(tracks)
        case .toggleSidebar:
            withAnimation(.snappy) { isSidebarHidden.toggle() }
        case .showWindow:
            toggleWindow()
        }
    }

    // MARK: Playback

    /// Plays a song from the list on screen; the rest of the list follows.
    func play(trackID: String) async {
        let playlist = selectedPlaylist.flatMap { $0.isFolder ? nil : $0 }
        let list = visibleTracks.map(\.id)
        await play(trackID: trackID, list: list.contains(trackID) ? list : [trackID],
                   playlistID: playlist?.id, sourceName: routeSourceName)
    }

    /// Plays an artist's songs (shuffled or in library order).
    func playArtist(_ name: String, shuffled: Bool) async {
        let ids = searchIndex.tracks(byArtist: name)
        guard let first = shuffled ? ids.randomElement() : ids.first else { return }
        if shuffled != player.shuffle { await setShuffle(shuffled, announce: false) }
        if shuffled { showToast("shuffle", "Shuffling \(name)") }
        await play(trackID: first, list: ids, playlistID: nil, sourceName: name)
    }

    /// Plays a song from the whole library (quick search, home screen).
    func playFromLibrary(trackID: String) async {
        await play(trackID: trackID, list: tracks.map(\.id), playlistID: nil, sourceName: "Songs")
    }

    func play(trackID: String, list: [String], playlistID: String?, sourceName: String) async {
        let newQueue = PlaybackQueue(start: trackID, list: list, playlistID: playlistID,
                                     sourceName: sourceName, shuffled: player.shuffle)
        await playQueued(trackID, queue: newQueue)
    }

    /// Jumps to a song in Up Next (keeping the queue), or plays it from the library.
    func playFromQueue(trackID: String) async {
        // Look ahead first: the same song may also be earlier in the list.
        if var queue, let index = queue.trackIDs[queue.index...].firstIndex(of: trackID)
            ?? queue.trackIDs.firstIndex(of: trackID) {
            queue.index = index
            await playQueued(trackID, queue: queue)
        } else if let playlistID = player.playlistID, let playlist = playlistsByID[playlistID] {
            await play(trackID: trackID, list: playlist.trackIDs, playlistID: playlistID, sourceName: playlist.name)
        } else {
            await playFromLibrary(trackID: trackID)
        }
    }

    /// Plays a whole playlist (or folder) through Flow's queue, so Up Next is
    /// always known and can be shown, searched and skipped through.
    func play(playlist: Playlist, shuffled: Bool) async {
        let ids = playlist.trackIDs
        guard let first = shuffled ? ids.randomElement() : ids.first else { return }
        if shuffled { showToast("shuffle", "Shuffling \(playlist.name)") }
        if shuffled != player.shuffle { await setShuffle(shuffled, announce: false) }
        let newQueue = PlaybackQueue(start: first, list: ids, playlistID: playlist.isFolder ? nil : playlist.id,
                                     sourceName: playlist.name, shuffled: shuffled)
        await playQueued(first, queue: newQueue)
    }

    /// Starts the next queued song just before the current one ends, so there's
    /// no gap and Music's Autoplay never gets a turn.
    ///
    /// Asking Music for its position takes ~0.2 s (measured), so that's done
    /// early, leaving only the play command for the last moment.
    private func scheduleAdvance() {
        guard !isAdvancing else { return }
        advanceTask?.cancel()
        guard let queue, player.isPlaying, player.trackID == queue.currentID, player.duration > 5 else { return }
        let checkAhead = 2.0, playAhead = 0.4
        let remaining = player.duration - player.currentPosition(at: Date())
        let request = playRequest
        advanceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, remaining - checkAhead)))
            guard !Task.isCancelled, let self else { return }
            self.isAdvancing = true
            let state = try? await MusicController.fetchState()
            var isDue = false
            if let state, state.isPlaying, state.trackID == self.queue?.currentID {
                let left = state.duration - state.currentPosition(at: Date())
                // More left than expected (seeked, buffering): reschedule below.
                if left < checkAhead + 1 {
                    try? await Task.sleep(for: .seconds(max(0, left - playAhead)))
                    // Not if you paused or jumped back meanwhile.
                    isDue = self.player.isPlaying
                        && self.player.duration - self.player.currentPosition(at: Date()) < checkAhead + 1
                }
            }
            self.isAdvancing = false
            guard request == self.playRequest else { return self.scheduleAdvance() }
            if isDue, let state {
                await self.playFollowing(repeatMode: state.repeatMode)
            } else {
                await self.refreshPlayer()
            }
        }
    }

    /// Shuffles the playlist chosen in Settings, or the whole library.
    func shuffleMainPlaylist() async {
        let name = settings.mainPlaylist
        guard !name.isEmpty else {
            guard let first = tracks.randomElement() else { return }
            showToast("shuffle", "Shuffling All Songs")
            if !player.shuffle { await setShuffle(true, announce: false) }
            return await playFromLibrary(trackID: first.id)
        }
        guard let playlist = playlist(named: name) else {
            return showToast("exclamationmark.triangle", "No playlist named “\(name)”. Choose one in Settings.")
        }
        await play(playlist: playlist, shuffled: true)
    }

    func next() async {
        if var queue {
            if let id = queue.advance(repeatAll: player.repeatMode == .all) {
                await playQueued(id, queue: queue)
            } else {
                showToast("stop.fill", "End of \(queue.sourceName)")
            }
        } else {
            await command { try await MusicController.next() }
        }
    }

    func previous() async {
        if player.currentPosition(at: Date()) > 3 || queue == nil {
            await command { try await MusicController.previous() }
        } else if var queue, let id = queue.goBack() {
            await playQueued(id, queue: queue)
        } else {
            await seek(to: 0)
        }
    }

    func setShuffle(_ enabled: Bool, announce: Bool = true) async {
        player.shuffle = enabled
        queue?.setShuffled(enabled)
        if announce { showToast(enabled ? "shuffle" : "arrow.right", enabled ? "Shuffle On" : "Shuffle Off") }
        await command(refresh: false) { try await MusicController.setShuffle(enabled) }
    }

    func playNext(trackID: String) {
        if queue != nil {
            queue?.playNext(trackID)
        } else if let current = player.trackID {
            // Keep what was coming up after it, so playback carries on.
            let rest = upcomingTracks(limit: 500).map(\.id)
            queue = PlaybackQueue(start: current, list: [current, trackID] + rest, playlistID: player.playlistID,
                                  sourceName: playingFromName ?? "Queue", shuffled: false)
        } else {
            Task { await playFromLibrary(trackID: trackID) }
            return
        }
        showToast("text.line.first.and.arrowtriangle.forward", "Playing Next")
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

    /// Up Next: Flow's queue if active, otherwise the rest of the playing playlist.
    var upNext: [Track] { upcomingTracks(limit: 30) }

    /// Songs coming up, from Flow's queue (or Music's playlist order as a fallback).
    func upcomingTracks(limit: Int) -> [Track] {
        if let queue { return queue.upcoming.prefix(limit).compactMap { tracksByID[$0] } }
        guard !player.shuffle, let id = player.playlistID, let playlist = playlistsByID[id],
              let current = player.trackID, let index = playlist.trackIDs.firstIndex(of: current)
        else { return [] }
        return playlist.trackIDs.dropFirst(index + 1).prefix(limit).compactMap { tracksByID[$0] }
    }

    /// Takes the song at `offset` (0 = next up) out of the queue.
    func removeFromQueue(offset: Int) {
        queue?.removeUpcoming(at: offset)
    }

    /// Moves queued songs (drag and drop in the queue panel).
    func moveInQueue(from source: IndexSet, to destination: Int) {
        queue?.moveUpcoming(from: source, to: destination)
    }

    func clearQueue() {
        queue?.clearUpcoming()
        showToast("xmark.circle", "Cleared Up Next")
    }

    var playingFromName: String? {
        if let queue { return queue.sourceName }
        return player.playlistID.flatMap { playlistsByID[$0]?.name }
    }

    // MARK: Library edits

    func toggleFavourite(trackID: String) async {
        let newValue = !(tracksByID[trackID]?.favorited ?? (trackID == player.trackID && player.favorited))
        do {
            let favourited = try await MusicController.setFavourite(newValue, trackID: trackID)
            if trackID == player.trackID { player.favorited = favourited }
            if var track = tracksByID[trackID] {
                track.favorited = favourited
                replaceTrack(track)
            }
            updateFavouritesPlaylist(trackID: trackID, favourited: favourited)
            showToast(favourited ? "heart.fill" : "heart.slash", favourited ? "Added to Favourites" : "Removed from Favourites")
        } catch {
            showError(error)
        }
    }

    func addCurrentTrack(toPlaylistNamed name: String) async {
        guard let id = player.trackID else { return showToast("exclamationmark.triangle", "Nothing is playing") }
        await add(trackID: id, toPlaylistNamed: name)
    }

    func add(trackID: String, toPlaylistNamed name: String) async {
        guard !name.isEmpty else {
            return showToast("plus.circle", "Choose a quick-add playlist in Settings → General")
        }
        guard let playlist = playlist(named: name), playlist.isEditable else {
            return showToast("exclamationmark.triangle", "No editable playlist named “\(name)”")
        }
        do {
            switch try await MusicController.add(trackID: trackID, toPlaylist: playlist.id) {
            case .added:
                appendTrack(trackID, toPlaylist: playlist.id)
                showToast("plus.circle.fill", "Added to \(name)")
            case .alreadyThere:
                showToast("checkmark.circle", "Already in \(name)")
            }
        } catch {
            showError(error)
        }
    }

    var editablePlaylists: [Playlist] { playlists.filter(\.isEditable) }

    // MARK: Navigation

    func jumpToCurrentTrack() {
        guard let id = player.trackID else { return }
        isNowPlayingPresented = false
        let sourceID = queue?.playlistID ?? player.playlistID
        if let sourceID, let playlist = playlistsByID[sourceID], playlist.kind != .library,
           playlist.trackIDs.contains(id) {
            route = .playlist(sourceID)
        } else if !visibleTracks.contains(where: { $0.id == id }) {
            route = .songs
        }
        filterText = ""
        selectedTrackID = id
        scrollTarget = id
    }

    private func moveSelection(by delta: Int) {
        guard !visibleTracks.isEmpty else { return }
        let index = selectedTrackID.flatMap { id in visibleTracks.firstIndex { $0.id == id } }
        let next = index.map { min(max($0 + delta, 0), visibleTracks.count - 1) } ?? 0
        selectedTrackID = visibleTracks[next].id
        scrollTarget = selectedTrackID
    }

    func reveal(trackID: String) {
        Task { await command(refresh: false) { try await MusicController.reveal(trackID: trackID) } }
    }

    /// Show Flow, or hide it if you're already looking at it. Raycast's
    /// "hide/unhide app" hotkey relies on this: Flow has no Dock icon, so
    /// Raycast never sees it as the front app and always just reopens it.
    func toggleWindow() {
        if isMainWindowFocused {
            NSApp.hide(nil)
        } else {
            showWindow()
        }
    }

    func showWindow() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        let wasParked = isMainWindowParked
        isMainWindowParked = false
        if let mainWindow, mainWindow.isVisible || wasParked {
            mainWindow.makeKeyAndOrderFront(nil)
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
        guard var playlist = favouritesPlaylist else { return }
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
        withAnimation(.snappy) { self.toast = toast }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if self.toast?.id == toast.id { withAnimation(.snappy) { self.toast = nil } }
        }
    }

    private func showError(_ error: Error) {
        Log.music.error("Command failed: \(error.localizedDescription, privacy: .public)")
        showToast("exclamationmark.triangle", error.localizedDescription)
    }
}

enum SearchMode { case search, queue }
enum SearchPlacement { case window, panel }

/// Sort options for track lists.
enum TrackSort: String, CaseIterable, Identifiable {
    case playlistOrder, title, artist, album, recentlyAdded, mostPlayed, duration

    var id: String { rawValue }

    var label: String {
        switch self {
        case .playlistOrder: "Playlist Order"
        case .title: "Title"
        case .artist: "Artist"
        case .album: "Album"
        case .recentlyAdded: "Recently Added"
        case .mostPlayed: "Most Played"
        case .duration: "Duration"
        }
    }

    func apply(to tracks: inout [Track]) {
        switch self {
        case .playlistOrder: break
        case .title: tracks.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .artist: tracks.sort { ($0.artist, $0.album) < ($1.artist, $1.album) }
        case .album: tracks.sort { ($0.album, $0.artist) < ($1.album, $1.artist) }
        case .recentlyAdded: tracks.sort { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
        case .mostPlayed: tracks.sort { $0.playCount > $1.playCount }
        case .duration: tracks.sort { $0.duration < $1.duration }
        }
    }
}
