import AppKit

/// A key-capable utility panel can borrow keyboard focus without moving a
/// full-screen app out of its Space or activating a different desktop.
@MainActor
final class NotesPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 661),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable,
                               .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "Lightweight Notes"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        toolbarStyle = .unified
        titlebarSeparatorStyle = .none
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        animationBehavior = .none
        minSize = NSSize(width: 740, height: 400)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary]
    }

    /// Preserve the user's placement on the same screen. On another screen,
    /// move the panel to the pointer's display and keep the titlebar reachable.
    func placeOnActiveScreen(center: Bool = false) {
        guard let display = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { return }
        let rect = Self.fittedFrame(frame, in: display.visibleFrame, center: center || display != screen)
        if rect != frame { setFrame(rect, display: false) }
    }

    static func fittedFrame(_ original: NSRect, in bounds: NSRect, center: Bool) -> NSRect {
        let width = min(original.width, bounds.width)
        let height = min(original.height, bounds.height)
        let x = center ? bounds.midX - width / 2 : original.minX
        let y = center ? bounds.midY - height / 2 : original.minY
        return NSRect(x: min(max(bounds.minX, x.rounded()), bounds.maxX - width),
                      y: min(max(bounds.minY, y.rounded()), bounds.maxY - height),
                      width: width, height: height)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // An accessory-style panel can be key while the menu bar still belongs
        // to the full-screen application underneath it.
        if isKeyWindow, !NSApp.isActive, event.modifierFlags.contains(.command),
           NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
