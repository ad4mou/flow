import Foundation

/// Every action that can be bound to a key. Adding a case here makes it show
/// up in Settings automatically; give it a default in `defaultBindings`.
enum ShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    // Playback
    case playPause, nextTrack, previousTrack, seekForward, seekBackward
    case volumeUp, volumeDown, toggleShuffle, cycleRepeat
    case shuffleMainPlaylist
    // Library
    case toggleFavourite, addToQuickPlaylist1, addToQuickPlaylist2
    // Navigation
    case quickSearch, filter, jumpToCurrent, goToLibrary, goToMainPlaylist, goToFavourites
    case playSelection, refreshLibrary, toggleSidebar, showWindow

    var id: String { rawValue }

    enum Group: String, CaseIterable {
        case playback = "Playback"
        case library = "Library"
        case navigation = "Navigation"
    }

    var group: Group {
        switch self {
        case .playPause, .nextTrack, .previousTrack, .seekForward, .seekBackward, .volumeUp,
             .volumeDown, .toggleShuffle, .cycleRepeat, .shuffleMainPlaylist:
            .playback
        case .toggleFavourite, .addToQuickPlaylist1, .addToQuickPlaylist2:
            .library
        case .quickSearch, .filter, .jumpToCurrent, .goToLibrary, .goToMainPlaylist, .goToFavourites,
             .playSelection, .refreshLibrary, .toggleSidebar, .showWindow:
            .navigation
        }
    }

    /// Title for Settings and menus. Playlist names come from Settings.
    func title(settings: AppSettings) -> String {
        switch self {
        case .playPause: "Play / Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .seekForward: "Skip Forward 10s"
        case .seekBackward: "Skip Back 10s"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .toggleShuffle: "Toggle Shuffle"
        case .cycleRepeat: "Cycle Repeat"
        case .shuffleMainPlaylist: "Shuffle “\(settings.mainPlaylist)”"
        case .toggleFavourite: "Favourite Current Song"
        case .addToQuickPlaylist1: "Add Current Song to “\(settings.quickPlaylist1)”"
        case .addToQuickPlaylist2: "Add Current Song to “\(settings.quickPlaylist2)”"
        case .quickSearch: "Quick Search"
        case .filter: "Filter Current List"
        case .jumpToCurrent: "Jump to Current Song"
        case .goToLibrary: "Go to Library"
        case .goToMainPlaylist: "Go to “\(settings.mainPlaylist)”"
        case .goToFavourites: "Go to “\(settings.favouritesPlaylist)”"
        case .playSelection: "Play Selected Song"
        case .refreshLibrary: "Refresh Library"
        case .toggleSidebar: "Toggle Sidebar"
        case .showWindow: "Show Flow Window"
        }
    }

}

/// The bindings for one action: one in-app shortcut and one system-wide one.
struct ShortcutBinding: Codable, Hashable, Sendable {
    /// Works while Flow is the active app.
    var app: KeyCombo?
    /// Works from any app (registered as a global hot key).
    var global: KeyCombo?
}

extension ShortcutAction {
    static let defaultBindings: [ShortcutAction: ShortcutBinding] = [
        .playPause: .init(app: KeyCombo("space"), global: KeyCombo("space", option: true, control: true)),
        .nextTrack: .init(app: KeyCombo("right", command: true), global: KeyCombo("right", option: true, control: true)),
        .previousTrack: .init(app: KeyCombo("left", command: true), global: KeyCombo("left", option: true, control: true)),
        .seekForward: .init(app: KeyCombo("right", option: true)),
        .seekBackward: .init(app: KeyCombo("left", option: true)),
        .volumeUp: .init(app: KeyCombo("up", command: true), global: KeyCombo("up", option: true, control: true)),
        .volumeDown: .init(app: KeyCombo("down", command: true), global: KeyCombo("down", option: true, control: true)),
        .toggleShuffle: .init(app: KeyCombo("s", command: true, option: true)),
        .cycleRepeat: .init(app: KeyCombo("r", command: true, option: true)),
        .shuffleMainPlaylist: .init(app: KeyCombo("s", command: true, shift: true), global: KeyCombo("s", option: true, control: true)),
        .toggleFavourite: .init(app: KeyCombo("l", command: true), global: KeyCombo("l", option: true, control: true)),
        .addToQuickPlaylist1: .init(app: KeyCombo("g", command: true, shift: true), global: KeyCombo("g", option: true, control: true)),
        .addToQuickPlaylist2: .init(app: KeyCombo("w", command: true, shift: true), global: KeyCombo("w", option: true, control: true)),
        .quickSearch: .init(app: KeyCombo("k", command: true)),
        .filter: .init(app: KeyCombo("f", command: true)),
        .jumpToCurrent: .init(app: KeyCombo("j", command: true)),
        .goToLibrary: .init(app: KeyCombo("1", command: true)),
        .goToMainPlaylist: .init(app: KeyCombo("2", command: true)),
        .goToFavourites: .init(app: KeyCombo("3", command: true)),
        .playSelection: .init(app: KeyCombo("return")),
        .refreshLibrary: .init(app: KeyCombo("r", command: true)),
        .toggleSidebar: .init(app: KeyCombo("s", command: true, control: true)),
        .showWindow: .init(global: KeyCombo("m", option: true, control: true)),
    ]
}
