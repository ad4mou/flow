import AppKit

/// Routes key presses inside Flow to `ShortcutAction`s.
///
/// A local event monitor sees every key-down before views and menus do, so
/// any binding (even ⌘-keys used by menus) works. Bindings without ⌘/⌥/⌃
/// are skipped while a text field is being edited, so typing a search for
/// "space" doesn't pause the music.
@MainActor
final class KeyboardRouter {
    private var monitor: Any?
    private var lookup: [KeyCombo: ShortcutAction] = [:]
    private let perform: (ShortcutAction) -> Void
    /// Whether list navigation keys (arrows, Return) should drive the song list.
    private let isListFocused: () -> Bool
    /// Esc in the main window (closes what's on top); false if nothing to close.
    private let escape: () -> Bool
    /// Called with the typed text when a letter is typed with nothing focused.
    private let typeToSearch: (String) -> Bool

    /// While set (e.g. a shortcut recorder is listening), keys go there instead.
    var captureHandler: ((NSEvent) -> Bool)?

    init(perform: @escaping (ShortcutAction) -> Void, isListFocused: @escaping () -> Bool,
         escape: @escaping () -> Bool, typeToSearch: @escaping (String) -> Bool) {
        self.perform = perform
        self.isListFocused = isListFocused
        self.escape = escape
        self.typeToSearch = typeToSearch
    }

    func update(settings: AppSettings) {
        var lookup: [KeyCombo: ShortcutAction] = [:]
        for action in ShortcutAction.allCases {
            if let combo = settings.binding(for: action).app { lookup[combo] = action }
        }
        self.lookup = lookup
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // Local monitors are always called on the main thread.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated { self.handle(event) }
            return consumed ? nil : event
        }
    }

    /// Returns true if the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        if let captureHandler { return captureHandler(event) }
        // Esc closes the search bar or mini player.
        if event.keyCode == 53, let panel = event.window as? FloatingPanel, let onEscape = panel.onEscape {
            onEscape()
            return true
        }
        if event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           !Self.isEditingText(in: event.window),
           event.window?.identifier?.rawValue.contains("Settings") != true,
           escape() {
            return true
        }
        guard let combo = KeyCombo(event: event) else { return false }
        guard let action = lookup[combo] else { return startTypeToSearch(event, combo: combo) }
        if !combo.hasModifiers && Self.isEditingText(in: event.window) { return false }
        // Keys in other windows (Settings) and plain list-navigation keys while a
        // palette is open belong to those views.
        if event.window?.identifier?.rawValue.contains("Settings") == true && !combo.hasModifiers { return false }
        let listActions: Set<ShortcutAction> = [.selectNextRow, .selectPreviousRow, .playSelection]
        if listActions.contains(action) && !isListFocused() { return false }
        perform(action)
        return true
    }

    /// Typing a letter or digit with no text field focused opens quick search
    /// with that letter, so you can just start typing a song name.
    private func startTypeToSearch(_ event: NSEvent, combo: KeyCombo) -> Bool {
        guard !combo.hasModifiers, !Self.isEditingText(in: event.window),
              event.window?.identifier?.rawValue.contains("Settings") != true,
              let text = event.characters, text.count == 1,
              text.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) })
        else { return false }
        return typeToSearch(text)
    }

    private static func isEditingText(in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        if let textView = responder as? NSTextView { return textView.isEditable }
        return responder is NSTextField
    }
}
