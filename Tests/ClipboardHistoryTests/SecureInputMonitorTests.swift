import Foundation
import Testing
@testable import ClipboardHistory

struct SecureInputMonitorTests {
    private static let loginwindowPID: pid_t = 447
    private static let otherAppPID: pid_t = 900

    private func monitor(_ state: SecureInputMonitor.SystemState) -> SecureInputMonitor {
        SecureInputMonitor(
            stuckThreshold: 60,
            readState: { state },
            processPath: { pid in
                pid == Self.loginwindowPID
                    ? SecureInputMonitor.loginwindowPath
                    : "/Applications/Other.app/Contents/MacOS/Other"
            }
        )
    }

    @Test func disabledIsInactive() {
        let m = monitor(.init(enabled: false, holderPID: nil, screenLocked: false))
        #expect(m.check().active == false)
    }

    @Test func leakedLoginwindowHoldWhileUnlockedIsIgnored() {
        let m = monitor(.init(enabled: true, holderPID: Self.loginwindowPID, screenLocked: false))
        let start = Date()
        #expect(m.check(now: start).active == false)
        #expect(m.check(now: start.addingTimeInterval(120)).stuck == false)
    }

    @Test func loginwindowHoldWhileLockedStillBlocks() {
        let m = monitor(.init(enabled: true, holderPID: Self.loginwindowPID, screenLocked: true))
        #expect(m.check().active == true)
    }

    @Test func otherAppHoldStillBlocksAndBecomesStuck() {
        let m = monitor(.init(enabled: true, holderPID: Self.otherAppPID, screenLocked: false))
        let start = Date()
        let first = m.check(now: start)
        #expect(first.active == true)
        #expect(first.stuck == false)
        #expect(m.check(now: start.addingTimeInterval(61)).stuck == true)
    }

    @Test func unknownHolderStillBlocks() {
        let m = monitor(.init(enabled: true, holderPID: nil, screenLocked: false))
        #expect(m.check().active == true)
    }

    @Test func realSystemStateSeesLoginwindowPath() {
        // Sanity check of the live readers against this machine's real loginwindow.
        let state = SecureInputMonitor.currentSystemState()
        if let pid = state.holderPID, state.enabled {
            #expect(SecureInputMonitor.path(of: pid) != nil)
        }
    }
}
