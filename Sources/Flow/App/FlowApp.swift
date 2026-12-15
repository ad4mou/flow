import SwiftUI

@main
struct FlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var model: AppModel { appDelegate.model }

    var body: some Scene {
        Window("Flow", id: "main") {
            RootView(model: model)
                .frame(minWidth: 340, minHeight: 300)
                .background(WindowOpener(model: model))
        }
        .defaultSize(width: 1280, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands { FlowCommands(model: model) }

        Settings {
            SettingsView(model: model)
        }

        MenuBarExtra(isInserted: Binding(
            get: { model.settings.showMenuBarPlayer },
            // Only write real changes: any write to an @Observable property
            // re-renders the scene, which calls this setter again.
            set: { if model.settings.showMenuBarPlayer != $0 { model.settings.showMenuBarPlayer = $0 } }
        )) {
            MiniPlayerView(model: model)
        } label: {
            Image(systemName: model.player.isPlaying ? "music.note" : "music.note.list")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    /// `flow://…` links (see `AppModel.handle(url:)`).
    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(model.handle(url:))
    }

    /// Keep running (menu bar player, global shortcuts) after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Hands the model a way to reopen the main window (for the global
/// "Show Flow" shortcut).
private struct WindowOpener: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.onAppear {
            model.openMainWindow = { openWindow(id: "main") }
        }
    }
}

/// Menu bar commands. Key presses are handled by `KeyboardRouter` before the
/// menu sees them; the menu shows the shortcuts for discoverability.
struct FlowCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            item(.toggleSidebar)
            item(.toggleNowPlaying)
            item(.quickSearch)
            item(.filter)
            item(.jumpToCurrent)
            Divider()
            item(.goHome)
            item(.goToLibrary)
            item(.goToMainPlaylist)
            item(.goToFavourites)
            Divider()
            item(.refreshLibrary)
        }
        CommandMenu("Controls") {
            item(.playPause)
            item(.nextTrack)
            item(.previousTrack)
            item(.seekForward)
            item(.seekBackward)
            Divider()
            item(.shuffleMainPlaylist)
            item(.toggleShuffle)
            item(.cycleRepeat)
            Divider()
            item(.volumeUp)
            item(.volumeDown)
        }
        CommandMenu("Song") {
            item(.toggleFavourite)
            item(.addToQuickPlaylist1)
            item(.addToQuickPlaylist2)
        }
    }

    /// A menu item that displays the action's in-app shortcut. Only shortcuts
    /// with ⌘/⌥/⌃ are attached: a bare key in a menu would fire while typing.
    @ViewBuilder
    private func item(_ action: ShortcutAction) -> some View {
        let button = Button(action.title(settings: model.settings)) { model.perform(action) }
        if let combo = model.settings.binding(for: action).app, combo.hasModifiers,
           let shortcut = combo.swiftUIShortcut {
            button.keyboardShortcut(shortcut)
        } else {
            button
        }
    }
}

private extension KeyCombo {
    var swiftUIShortcut: KeyboardShortcut? {
        let equivalent: KeyEquivalent
        switch key {
        case "space": equivalent = .space
        case "return": equivalent = .return
        case "tab": equivalent = .tab
        case "delete": equivalent = .delete
        case "escape": equivalent = .escape
        case "left": equivalent = .leftArrow
        case "right": equivalent = .rightArrow
        case "up": equivalent = .upArrow
        case "down": equivalent = .downArrow
        default:
            guard key.count == 1, let character = key.first else { return nil }
            equivalent = KeyEquivalent(character)
        }
        var modifiers: EventModifiers = []
        if command { modifiers.insert(.command) }
        if option { modifiers.insert(.option) }
        if control { modifiers.insert(.control) }
        if shift { modifiers.insert(.shift) }
        return KeyboardShortcut(equivalent, modifiers: modifiers)
    }
}
