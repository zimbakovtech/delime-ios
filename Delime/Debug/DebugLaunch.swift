#if DEBUG
import SwiftData
import SwiftUI

/// Launch arguments for screenshots: `-DelimeDemoData YES` (wipe and seed), `-DelimeSkipLock YES`,
/// `-DelimeRoute <AppRoute>`.
enum DebugLaunch {
    static var arguments: UserDefaults { .standard }
    static var skipsLock: Bool { arguments.bool(forKey: "DelimeSkipLock") || arguments.bool(forKey: "DelimeDemoData") }

    @MainActor
    static func apply(context: ModelContext) {
        if arguments.bool(forKey: "DelimeDemoData") {
            DemoData.reseed(context: context)
        }
        if let raw = arguments.string(forKey: "DelimeRoute"), let route = AppRoute(rawValue: raw) {
            Router.shared.open(route)
        }
    }
}
#endif
