import LocalAuthentication
import OSLog
import SwiftUI
import UIKit

extension View {
    /// Face ID lock and the app-switcher cover (SPEC §5.9). Both live in a window above every sheet;
    /// Router state keeps changing underneath, so deep links and notification taps show once unlocked.
    func lockGate() -> some View {
        modifier(LockGate())
    }
}

private struct LockGate: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @State private var lock = LockController()

    func body(content: Content) -> some View {
        content.onChange(of: phase, initial: true) { _, phase in lock.sceneChanged(to: phase) }
    }
}

@MainActor @Observable
final class LockController {
    private(set) var isLocked = false
    @ObservationIgnored private var coldLaunch = true
    @ObservationIgnored private var backgroundedAt: Date?
    @ObservationIgnored private var authenticating = false
    @ObservationIgnored private var window: UIWindow?

    func sceneChanged(to phase: ScenePhase) {
        #if DEBUG
        if let pinned = LockDemo.state {
            isLocked = pinned == "lockScreen"
            return show(true)
        }
        #endif
        let mode = Self.mode
        guard phase == .active else {
            if phase == .background { backgroundedAt = .now }
            // Inactive too: the app switcher's card is taken from what's on screen.
            return show(isLocked || mode != .off)
        }
        let returning = coldLaunch || backgroundedAt != nil
        if LockPolicy.shouldLock(mode: mode, coldLaunch: coldLaunch, backgroundedAt: backgroundedAt, now: .now) {
            isLocked = true
            // Typing must not reach a field hidden behind the lock.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        coldLaunch = false
        backgroundedAt = nil
        show(isLocked)
        // Ask once as the lock appears; after a cancel, "Unlock" asks again.
        if isLocked, returning { unlock() }
    }

    func unlock() {
        guard !authenticating else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set: a lock nobody can open would shut the owner out.
            Logger.lock.notice("Opened without authentication: \(error?.localizedDescription ?? "", privacy: .public)")
            return open()
        }
        authenticating = true
        Task {
            defer { authenticating = false }
            do {
                if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock Delime")) {
                    open()
                }
            } catch let error as LAError where error.code == .passcodeNotSet || error.code == .biometryNotAvailable {
                Logger.lock.notice("Opened without authentication: \(error.localizedDescription, privacy: .public)")
                open()
            } catch {
                Logger.lock.info("Still locked: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func open() {
        isLocked = false
        show(false)
    }

    /// `-DelimeSkipLock YES` (and demo data) turn the lock off so screenshots never show it.
    private static var mode: Settings.LockMode {
        #if DEBUG
        if DebugLaunch.skipsLock { return .off }
        #endif
        return Settings.lockMode
    }

    /// Its own window, so it also covers sheets, full-screen covers and alerts.
    private func show(_ visible: Bool) {
        if visible, window == nil,
           let scene = UIApplication.shared.connectedScenes.lazy.compactMap({ $0 as? UIWindowScene }).first {
            let window = UIWindow(windowScene: scene)
            // Above the app's window (which presents its sheets and alerts), below the status bar.
            window.windowLevel = .normal + 1
            // VoiceOver must not reach the app (and its amounts) behind the lock.
            window.accessibilityViewIsModal = true
            window.rootViewController = UIHostingController(rootView: LockOverlay(lock: self))
            self.window = window
        }
        guard let window, window.isHidden == visible else { return }
        if visible {
            window.makeKeyAndVisible()
        } else {
            window.isHidden = true
            window.windowScene?.windows.first { $0 !== window && $0.windowLevel == .normal }?.makeKey()
        }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

private struct LockOverlay: View {
    let lock: LockController

    var body: some View {
        LockedView(unlock: lock.isLocked ? { lock.unlock() } : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .tint(.brand) // its own window, so the app's tint doesn't reach it
    }
}

#if DEBUG
/// `-DelimeDemoState lockScreen | lockCover` pins the locked screen or the cover for screenshots.
enum LockDemo {
    static let state = UserDefaults.standard.string(forKey: "DelimeDemoState")
        .flatMap { ["lockScreen", "lockCover"].contains($0) ? $0 : nil }
}
#endif
