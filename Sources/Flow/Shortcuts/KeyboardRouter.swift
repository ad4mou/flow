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

    /// While set (e.g. a shortcut recorder is listening), keys go there instead.
    var captureHandler: ((NSEvent) -> Bool)?

    init(perform: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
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
        guard let combo = KeyCombo(event: event), let action = lookup[combo] else { return false }
        if !combo.hasModifiers && Self.isEditingText(in: event.window) { return false }
        // Return is only meaningful for the track list; let other controls have it.
        if action == .playSelection && !(event.window?.firstResponder is NSTableView) { return false }
        perform(action)
        return true
    }

    private static func isEditingText(in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        if let textView = responder as? NSTextView { return textView.isEditable }
        return responder is NSTextField
    }
}
