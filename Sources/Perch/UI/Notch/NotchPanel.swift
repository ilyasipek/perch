import AppKit
import SwiftUI

/// Borderless, transparent panel above the menu bar, on every Space, that never takes focus.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    // Clicks work without making the panel key, so the app you're typing in keeps focus. Only a
    // click in a text field (the todo input) makes it key, and only until it loses focus.
    private var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !acceptsKeyboard,
           let hit = contentView?.hitTest(event.locationInWindow),
           sequence(first: hit, next: \.superview).contains(where: { $0 is NSTextField || $0 is NSText }) {
            acceptsKeyboard = true
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        acceptsKeyboard = false
    }

    /// Hands the keyboard back to the app you were in.
    func endTyping() {
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        acceptsKeyboard = false
        orderOut(nil)
        orderFrontRegardless()
    }
}

/// Invisible view over the closed notch that notices the pointer and clicks.
final class NotchHotZoneView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Lets the first click on a non-key panel press the button under it.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
