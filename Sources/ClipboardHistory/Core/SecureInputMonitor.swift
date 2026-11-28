import Carbon.HIToolbox
import CoreGraphics
import Darwin
import Foundation

/// Wraps IsSecureEventInputEnabled() (spec §6.2): capture must skip while a secure text
/// field (password field, sudo prompt) has keyboard focus. Also tracks the well-known
/// "secure input stuck on" ecosystem issue so the menu bar icon can explain why capture
/// silently stopped.
///
/// Exception: macOS sometimes leaves secure input enabled by loginwindow after the user
/// unlocks the Mac, and only a logout clears it. loginwindow legitimately needs secure
/// input only while the lock/login screen is showing — and nothing can be copied then —
/// so a loginwindow hold while the screen is unlocked is treated as a leak and ignored.
final class SecureInputMonitor {
    /// Snapshot of the system's secure-input state.
    struct SystemState {
        var enabled: Bool
        var holderPID: pid_t?
        var screenLocked: Bool
    }

    static let loginwindowPath = "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"

    /// How long continuous secure input must persist before we call it "stuck".
    private let stuckThreshold: TimeInterval
    private let readState: () -> SystemState
    private let processPath: (pid_t) -> String?

    private var activeSince: Date?

    init(
        stuckThreshold: TimeInterval = 60,
        readState: @escaping () -> SystemState = SecureInputMonitor.currentSystemState,
        processPath: @escaping (pid_t) -> String? = SecureInputMonitor.path(of:)
    ) {
        self.stuckThreshold = stuckThreshold
        self.readState = readState
        self.processPath = processPath
    }

    func check(now: Date = Date()) -> (active: Bool, stuck: Bool) {
        guard isEffectivelyActive(readState()) else {
            activeSince = nil
            return (false, false)
        }
        if activeSince == nil {
            activeSince = now
        }
        let stuck = now.timeIntervalSince(activeSince ?? now) >= stuckThreshold
        return (true, stuck)
    }

    private func isEffectivelyActive(_ state: SystemState) -> Bool {
        guard state.enabled else { return false }
        if !state.screenLocked,
           let pid = state.holderPID,
           processPath(pid) == Self.loginwindowPath {
            return false // leaked loginwindow hold — see type comment
        }
        return true
    }

    static func currentSystemState() -> SystemState {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        let pid = (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value
        let locked = (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
        return SystemState(
            enabled: IsSecureEventInputEnabled(),
            holderPID: pid.flatMap { $0 > 0 ? $0 : nil },
            screenLocked: locked
        )
    }

    static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }
}
