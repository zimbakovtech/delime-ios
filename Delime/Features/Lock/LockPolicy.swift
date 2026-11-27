import Foundation

/// When Face ID is asked for (SPEC §5.9).
enum LockPolicy {
    /// "After 5 minutes away".
    static let grace: TimeInterval = 5 * 60

    /// `backgroundedAt` is when the scene last went to the background (nil when it only went inactive,
    /// e.g. for Control Center or the Face ID prompt itself).
    static func shouldLock(mode: Settings.LockMode, coldLaunch: Bool, backgroundedAt: Date?, now: Date) -> Bool {
        guard mode != .off else { return false }
        if coldLaunch { return true }
        guard let backgroundedAt else { return false }
        return mode == .onLaunch || now.timeIntervalSince(backgroundedAt) >= grace
    }
}
