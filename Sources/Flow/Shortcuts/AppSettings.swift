import Foundation

/// User settings, saved as readable JSON in
/// `~/Library/Application Support/Flow/settings.json`.
struct AppSettings: Codable, Equatable, Sendable {
    /// Bindings keyed by `ShortcutAction.rawValue`. Missing actions fall back
    /// to their defaults, so new actions appear without breaking old files.
    var shortcuts: [String: ShortcutBinding] = [:]

    // Playlists are stored by name and resolved to an ID at runtime, so they
    // keep working if Music changes IDs or iCloud moves things. "" = not chosen.

    /// The playlist "Shuffle …" plays; "" = the whole library.
    var mainPlaylist = ""
    /// "" = Music's own Favourite Songs playlist.
    var favouritesPlaylist = ""
    var quickPlaylist1 = ""
    var quickPlaylist2 = ""

    var mainPlaylistTitle: String { mainPlaylist.isEmpty ? "All Songs" : mainPlaylist }
    var favouritesPlaylistTitle: String { favouritesPlaylist.isEmpty ? "Favourite Songs" : favouritesPlaylist }

    /// Playlists hidden from the sidebar.
    var hiddenPlaylists: [String] = ["Music Videos"]
    var showMenuBarPlayer = false

    var theme = ThemeSettings()
    /// Custom playlist covers, keyed by playlist persistent ID.
    var playlistStyles: [String: PlaylistStyle] = [:]

    init() {}

    func binding(for action: ShortcutAction) -> ShortcutBinding {
        shortcuts[action.rawValue] ?? ShortcutAction.defaultBindings[action] ?? ShortcutBinding()
    }

    mutating func setBinding(_ binding: ShortcutBinding, for action: ShortcutAction) {
        shortcuts[action.rawValue] = binding
    }

    // Tolerant decoding: any missing field keeps its default value.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        shortcuts = try c.decodeIfPresent([String: ShortcutBinding].self, forKey: .shortcuts) ?? d.shortcuts
        mainPlaylist = try c.decodeIfPresent(String.self, forKey: .mainPlaylist) ?? d.mainPlaylist
        favouritesPlaylist = try c.decodeIfPresent(String.self, forKey: .favouritesPlaylist) ?? d.favouritesPlaylist
        quickPlaylist1 = try c.decodeIfPresent(String.self, forKey: .quickPlaylist1) ?? d.quickPlaylist1
        quickPlaylist2 = try c.decodeIfPresent(String.self, forKey: .quickPlaylist2) ?? d.quickPlaylist2
        hiddenPlaylists = try c.decodeIfPresent([String].self, forKey: .hiddenPlaylists) ?? d.hiddenPlaylists
        showMenuBarPlayer = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarPlayer) ?? d.showMenuBarPlayer
        theme = try c.decodeIfPresent(ThemeSettings.self, forKey: .theme) ?? d.theme
        playlistStyles = try c.decodeIfPresent([String: PlaylistStyle].self, forKey: .playlistStyles) ?? d.playlistStyles
    }

    // MARK: Disk

    static func load() -> AppSettings {
        guard let data = try? Data(contentsOf: AppPaths.settings),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return settings
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: AppPaths.settings, options: .atomic)
    }
}
