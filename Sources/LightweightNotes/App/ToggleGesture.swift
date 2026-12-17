import AppKit
import CoreGraphics

/// One gesture per press/release cycle. Defer until the first release so an
/// ordinary shortcut like ⌥⌘F never pulls focus away from the current app.
struct ToggleGesture {
    private enum Phase { case idle, partial, armed, suppressed }
    private var phase: Phase = .idle
    private var startActivity: UInt32 = 0

    mutating func sample(flags: CGEventFlags, activity: UInt32) -> Bool {
        let chord: CGEventFlags = [.maskAlternate, .maskCommand]
        let held = flags.intersection(chord)
        let modified = !flags.intersection([.maskControl, .maskShift, .maskSecondaryFn]).isEmpty
        if phase == .idle { startActivity = activity }
        if modified || activity != startActivity { phase = .suppressed }

        let fire = phase == .armed && held != chord
        if held.isEmpty {
            phase = .idle
        } else if fire {
            phase = .suppressed
        } else if phase != .suppressed {
            phase = held == chord ? .armed : .partial
        }
        return fire
    }
}

/// Read only the session modifier bits and aggregate input counts. No keyboard
/// event tap, captured keystrokes, or Accessibility access is required.
@MainActor
final class ModifierMonitor {
    private var timer: Timer?
    private var listening: NSObjectProtocol?
    private var gesture = ToggleGesture()
    private var tracking = false
    private var suspendedUntilRelease = true
    private let readFlags: () -> CGEventFlags
    private let readActivity: () -> UInt32
    private let toggle: () -> Void

    init(readFlags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) },
         readActivity: @escaping () -> UInt32 = ModifierMonitor.sessionActivity,
         toggle: @escaping () -> Void) {
        self.readFlags = readFlags
        self.readActivity = readActivity
        self.toggle = toggle
    }

    func start() {
        stop()
        // A hidden app can enter App Nap and miss brief chords. Maintain this
        // activity only during the active user session, and still allow sleep.
        listening = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Respond to the Option-Command shortcut while the panel is hidden")
        suspendedUntilRelease = true
        poll()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.003
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let listening { ProcessInfo.processInfo.endActivity(listening) }
        listening = nil
        gesture = ToggleGesture()
        tracking = false
    }

    private func poll() {
        let flags = readFlags()
        let active = !flags.intersection([.maskCommand, .maskAlternate]).isEmpty
        if suspendedUntilRelease {
            suspendedUntilRelease = active
            return
        }
        guard active || tracking else { return }
        tracking = active
        if gesture.sample(flags: flags, activity: readActivity()) { toggle() }
    }

    nonisolated private static func sessionActivity() -> UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyUp)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .otherMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .scrollWheel)
    }
}
