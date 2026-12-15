import Foundation

/// User settings, saved as readable JSON in
/// `~/Library/Application Support/Flow/settings.json`.
struct AppSettings: Codable, Equatable, Sendable {
    /// Bindings keyed by `ShortcutAction.rawValue`. Missing actions fall back
    /// to their defaults, so new actions appear without breaking old files.
    var shortcuts: [String: ShortcutBinding] = [:]

    /// The playlist "Shuffle …" plays (by name; resolved to an ID at runtime,
    /// so it keeps working if Music changes IDs or iCloud moves things).
    var mainPlaylist = "All Songs"
    var favouritesPlaylist = "Favourite Songs"
    var quickPlaylist1 = "Gym"
    var quickPlaylist2 = "Work"

    /// Playlists hidden from the sidebar.
    var hiddenPlaylists: [String] = ["Music Videos"]
    var showMenuBarPlayer = true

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
