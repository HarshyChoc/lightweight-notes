import AppKit
import XCTest
@testable import LightweightNotes

final class ModifierMonitorTests: XCTestCase {
    /// Feed deterministic modifier samples through the production run-loop
    /// timer. No key events are generated or delivered to other applications.
    @MainActor
    func testRealTimerAndResetBetweenSleepAndWake() async {
        let both: CGEventFlags = [.maskCommand, .maskAlternate]
        var flags = both
        var activity: UInt32 = 1
        var toggles = 0
        var samples = 0
        let monitor = ModifierMonitor(readFlags: {
            samples += 1
            return flags
        }, readActivity: { activity }) {
            toggles += 1
        }
        defer { monitor.stop() }
        func hold(_ input: CGEventFlags) async {
            let before = samples
            flags = input
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(5))
                if samples >= before + 2 { return }
            }
            XCTFail("The active monitor stopped sampling")
        }
        monitor.start()
        await hold([])
        XCTAssertEqual(toggles, 0, "Keys already down at launch are ignored")
        await hold(.maskCommand)
        await hold(both)
        await hold(.maskAlternate)
        await hold([])
        XCTAssertEqual(toggles, 1)
        await hold(both)
        activity += 1
        await hold([])
        XCTAssertEqual(toggles, 1, "Three-key shortcuts must not toggle the panel")
        await hold(both)
        monitor.stop()
        let atStop = samples
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(samples, atStop)
        monitor.start()
        await hold([])
        XCTAssertEqual(toggles, 1, "A chord interrupted by sleep is ignored")
        await hold(both)
        await hold([])
        XCTAssertEqual(toggles, 2)
    }
}
