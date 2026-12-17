// Disposable native window for testing a floating Notes panel across Spaces.
// Build with swiftc and pass the absolute path to the test .app as argument 1.
// This probe observes its own focus and window stacking. No other window names,
// text, screenshots, or keystrokes are read or recorded.
import AppKit

@MainActor
final class Probe: NSObject, NSApplicationDelegate {
    let target = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 840, height: 480),
        styleMask: [.titled, .closable, .resizable, .miniaturizable],
        backing: .buffered, defer: false
    )
    let input = NSTextView()
    var previous = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Notes Focus Probe"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.center()
        let controls = NSStackView(views: [
            NSButton(title: "Full Screen", target: self, action: #selector(fullScreen)),
            NSButton(title: "Close Probe", target: self, action: #selector(finish))
        ])
        let stack = NSStackView(views: [controls, input])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        window.contentView = stack
        input.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        input.font = .systemFont(ofSize: 24)
        input.textContainerInset = NSSize(width: 16, height: 16)
        input.string = "Temporary typing area for focus checks.\n"
        input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(input)
        Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.observe() }
        }
        Timer.scheduledTimer(withTimeInterval: 1200, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    @objc func fullScreen() {
        window.makeFirstResponder(input)
        window.toggleFullScreen(nil)
    }
    @objc func finish() {
        NSApp.terminate(nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func observe() {
        let workspace = NSWorkspace.shared
        let pid = workspace.runningApplications.first {
            $0.bundleURL?.standardizedFileURL == target
        }?.processIdentifier
        let frontPID = workspace.frontmostApplication?.processIdentifier
        let front = frontPID == getpid() ? "probe" : (pid != nil && frontPID == pid ? "notes" : "other")
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        let host = rows.firstIndex { $0[kCGWindowNumber as String] as? Int == window.windowNumber }
        let panel = rows.firstIndex { row in
            guard pid != nil, row[kCGWindowOwnerPID as String] as? Int32 == pid,
                  let rect = row[kCGWindowBounds as String] as? [String: NSNumber],
                  let width = rect["Width"]?.intValue, let height = rect["Height"]?.intValue
            else { return false }
            return width >= 500 && height >= 280
        }
        let fs = window.styleMask.contains(.fullScreen)
        let focused = window.isKeyWindow && window.firstResponder === input
        let above = panel.flatMap { panel in host.map { panel < $0 } } ?? false
        let state = "fullscreen=\(fs) front=\(front) typingInProbe=\(focused) probeOnScreen=\(host != nil) "
            + "notesRunning=\(pid != nil) notesOnScreen=\(panel != nil) "
            + "notesAboveProbe=\(above)"
        guard state != previous else { return }
        previous = state
        print(String(format: "%.2f", ProcessInfo.processInfo.systemUptime), state)
        fflush(stdout)
    }
}

guard CommandLine.arguments.count == 2 else {
    fatalError("Pass the absolute path of the test .app")
}
MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    let probe = Probe()
    application.delegate = probe
    withExtendedLifetime(probe) { application.run() }
}
