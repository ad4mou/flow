import AppKit
import SwiftUI

/// Where the mini player sits: its distance from the nearest corner of the
/// screen, so it lands in the same place on a laptop and a large display.
struct PanelPlacement: Codable, Equatable {
    var right = true
    var top = false
    var dx: CGFloat = 20
    var dy: CGFloat = 20

    init() {}

    init(frame: NSRect, in screen: NSRect) {
        right = frame.midX >= screen.midX
        top = frame.midY >= screen.midY
        dx = right ? screen.maxX - frame.maxX : frame.minX - screen.minX
        dy = top ? screen.maxY - frame.maxY : frame.minY - screen.minY
    }

    /// The bottom-left point for a panel of this size, always fully on screen.
    func origin(size: NSSize, in screen: NSRect) -> NSPoint {
        let x = right ? screen.maxX - dx - size.width : screen.minX + dx
        let y = top ? screen.maxY - dy - size.height : screen.minY + dy
        return NSPoint(x: max(screen.minX, min(x, screen.maxX - size.width)),
                       y: max(screen.minY, min(y, screen.maxY - size.height)))
    }

    private static let key = "miniPlayerPlacement"

    /// Changed only when you drag the mini player, never when macOS moves it.
    static var saved: PanelPlacement {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode(PanelPlacement.self, from: $0) } ?? PanelPlacement()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: key) }
}

/// Moves a panel with the mouse. macOS can do this itself for a window's
/// background, but not reliably through SwiftUI content.
@MainActor
final class PanelDragger {
    weak var panel: NSPanel?
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    var onEnd: (NSPanel) -> Void = { _ in }
    private var grab: NSSize?
    private var moved = false

    func begin() {
        guard let panel else { return }
        let point = mouse()
        grab = NSSize(width: point.x - panel.frame.minX, height: point.y - panel.frame.minY)
        moved = false
    }

    func drag() {
        guard let panel, let grab else { return }
        let point = mouse()
        panel.setFrameOrigin(NSPoint(x: point.x - grab.width, y: point.y - grab.height))
        moved = true
    }

    func end() {
        if moved, let panel { onEnd(panel) }
        grab = nil
        moved = false
    }
}

/// Goes behind a panel's content: dragging anything that isn't a control moves
/// the panel. Text and other plain content above it must let clicks through
/// (`allowsHitTesting(false)`).
struct PanelDragArea: NSViewRepresentable {
    let dragger: PanelDragger

    func makeNSView(context: Context) -> Area { Area(dragger: dragger) }
    func updateNSView(_ view: Area, context: Context) {}

    final class Area: NSView {
        let dragger: PanelDragger
        init(dragger: PanelDragger) {
            self.dragger = dragger
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { dragger.begin() }
        override func mouseDragged(with event: NSEvent) { dragger.drag() }
        override func mouseUp(with event: NSEvent) { dragger.end() }
    }
}
