import AppKit
import SwiftUI

/// A borderless panel that can take keyboard focus without activating Flow,
/// so it can pop up over any app, like Spotlight or Raycast.
final class FloatingPanel: NSPanel {
    init(size: NSSize, movable: Bool) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = movable
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Called when Esc is pressed in the panel (see `KeyboardRouter`).
    var onEscape: (() -> Void)?
    /// Called when the panel loses keyboard focus: you clicked elsewhere or
    /// switched app. Not called in the first moment after it appears.
    var onFocusLost: (() -> Void)?
    private var shownAt = Date.distantPast
    /// When a panel last had to unhide Flow to appear (see `AppModel`).
    static var unhidingForPanelAt = Date.distantPast
    private var resignObserver: NSObjectProtocol?

    /// Shows the panel and gives it the keyboard, without bringing Flow's
    /// other windows forward.
    func present() {
        if resignObserver == nil {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: self, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.focusLost() }
            }
        }
        shownAt = Date()
        // Showing any window unhides a hidden app, main window included.
        // Note it, so the app can keep the main window out of the way.
        if NSApp.isHidden { FloatingPanel.unhidingForPanelAt = Date() }
        makeKeyAndOrderFront(nil)
    }

    private func focusLost() {
        guard isVisible else { return }
        // Opened from a URL (Raycast, Alfred), macOS activates Flow right after
        // the panel appears and the main window grabs focus. Take it back.
        if Date().timeIntervalSince(shownAt) < 0.6 {
            DispatchQueue.main.async { [weak self] in self?.makeKeyAndOrderFront(nil) }
        } else {
            onFocusLost?()
        }
    }
}

// MARK: - Search panel

/// The search bar that works from anywhere (⌥K by default, ⌘K inside Flow).
@MainActor
final class SearchPanelController {
    private let model: AppModel
    private var panel: FloatingPanel?
    init(model: AppModel) {
        self.model = model
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        position(panel)
        panel.present()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> FloatingPanel {
        let panel = FloatingPanel(size: NSSize(width: 680, height: 560), movable: false)
        let host = NSHostingView(rootView: SearchPanelRoot(model: model))
        host.sizingOptions = []
        panel.contentView = host
        // Clicking elsewhere or Esc dismisses it, like Spotlight.
        panel.onFocusLost = { [weak self] in self?.model.isQuickSearchPresented = false }
        panel.onEscape = { [weak self] in self?.model.isQuickSearchPresented = false }
        return panel
    }

    /// Over Flow's window when Flow is in front, otherwise high on the current screen.
    private func position(_ panel: NSPanel) {
        let size = panel.frame.size
        if NSApp.isActive, let main = model.mainWindow, main.isVisible {
            let f = main.frame
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 40))
        } else if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.maxY - size.height - screen.height * 0.12))
        }
    }
}

/// Lays the search card at the top of the (transparent) panel.
private struct SearchPanelRoot: View {
    let model: AppModel

    var body: some View {
        VStack {
            if model.isQuickSearchPresented && model.searchPlacement == .panel {
                QuickSearchView(model: model)
                    .id(model.quickSearchSession)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 680, height: 560, alignment: .top)
        .tint(model.palette.accentColor)
        .fontDesign(model.settings.theme.fontDesign)
        .preferredColorScheme(model.settings.theme.colorScheme)
    }
}

// MARK: - Floating mini player

/// The mini player (⌃A from anywhere). It's a quick pop-up, not a window you
/// keep around: it appears with the keyboard focused on it, so Flow's
/// shortcuts work right away (⌘→ next, Space pause, ⌘L favourite, start
/// typing to search…), and it hides again when you press ⌃A or Esc, click
/// elsewhere or switch to another app.
@MainActor
final class FloatingPlayerController {
    private let model: AppModel
    private var panel: FloatingPanel?

    init(model: AppModel) {
        self.model = model
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // On the screen you're using.
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(PanelPlacement.saved.origin(size: panel.frame.size, in: screen))
        }
        panel.present()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> FloatingPanel {
        let panel = FloatingPanel(size: NSSize(width: 340, height: 92), movable: false)
        let dragger = PanelDragger()
        dragger.panel = panel
        // Remembers where you drag it.
        dragger.onEnd = { panel in
            guard let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
            PanelPlacement.saved = PanelPlacement(frame: panel.frame, in: screen)
        }
        panel.contentView = NSHostingView(rootView: FloatingPlayerView(model: model, dragger: dragger))
        panel.onEscape = { [weak self] in
            self?.hide()
            self?.model.restoreMainWindowFocus()
        }
        panel.onFocusLost = { [weak self] in self?.hide() }
        return panel
    }
}
