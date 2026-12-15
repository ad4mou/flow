import AppKit
import Carbon.HIToolbox

/// System-wide hot keys via Carbon's `RegisterEventHotKey`, which works from
/// any app and needs no Accessibility permission.
@MainActor
final class GlobalHotKeys {
    private var refs: [EventHotKeyRef] = []
    private var actionsByID: [UInt32: ShortcutAction] = [:]
    private var handlerInstalled = false
    private let perform: (ShortcutAction) -> Void

    /// Combos macOS refused (usually already taken by another app).
    private(set) var failed: [ShortcutAction] = []

    init(perform: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        actionsByID.removeAll()
    }

    func update(settings: AppSettings) {
        installHandlerIfNeeded()
        unregisterAll()
        failed.removeAll()

        for (index, action) in ShortcutAction.allCases.enumerated() {
            guard let combo = settings.binding(for: action).global else { continue }
            guard let keyCode = combo.carbonKeyCode else { failed.append(action); continue }
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(keyCode, combo.carbonModifiers,
                                             EventHotKeyID(signature: Self.signature, id: id),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actionsByID[id] = action
            } else {
                failed.append(action)
            }
        }
    }

    fileprivate func fire(id: UInt32) {
        if let action = actionsByID[id] { perform(action) }
    }

    private static let signature: OSType = 0x464C_4F57 // "FLOW"

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let hotKeys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.fire(id: hotKeyID.id) }
            return noErr
        }, 1, &spec, context, nil)
    }
}
