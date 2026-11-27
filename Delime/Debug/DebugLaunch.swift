#if DEBUG
import SwiftData
import SwiftUI

/// Launch arguments for screenshots: `-DelimeDemoData YES` (wipe and seed), `-DelimeSkipLock YES`,
/// `-DelimeRoute <AppRoute>`, `-DelimeDemoState <state>` (`empty`: no trips).
enum DebugLaunch {
    static var arguments: UserDefaults { .standard }
    static var state: String? { arguments.string(forKey: "DelimeDemoState") }
    static var skipsLock: Bool { arguments.bool(forKey: "DelimeSkipLock") || arguments.bool(forKey: "DelimeDemoData") }

    @MainActor
    static func apply(context: ModelContext) {
        if arguments.bool(forKey: "DelimeDemoData") {
            DemoData.reseed(context: context)
        }
        if state == "empty" {
            try? Ledger(context: context).deleteAllData()
        }
        if let raw = arguments.string(forKey: "DelimeRoute"), let route = AppRoute(rawValue: raw) {
            Router.shared.open(route)
        }
    }
}
#endif
