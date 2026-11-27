#if DEBUG
import DelimeCore
import SwiftData
import SwiftUI

/// Launch arguments for screenshots: `-DelimeDemoData YES` (wipe and seed), `-DelimeSkipLock YES`,
/// `-DelimeRoute <AppRoute>`, `-DelimeDemoState <state>` (`empty`: no trips; `settled`: the first trip's
/// plan recorded as paid; `direct`: the first trip with "Simplify debts" off).
enum DebugLaunch {
    @MainActor
    private static func firstTrip(_ context: ModelContext) -> Trip? {
        var descriptor = FetchDescriptor<Trip>(predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static var arguments: UserDefaults { .standard }
    static var state: String? { arguments.string(forKey: "DelimeDemoState") }
    static var route: String? { arguments.string(forKey: "DelimeRoute") }
    static var skipsLock: Bool { arguments.bool(forKey: "DelimeSkipLock") || arguments.bool(forKey: "DelimeDemoData") }

    @MainActor
    static func apply(context: ModelContext) {
        if arguments.bool(forKey: "DelimeDemoData") {
            DemoData.reseed(context: context)
        }
        if state == "empty" {
            try? Ledger(context: context).deleteAllData()
        }
        if let state, state.hasPrefix("autoBackup") {
            // A placeholder bookmark: the screen shows the state; a real run would report the folder unreachable.
            var backup = AutoBackupState(bookmark: Data([1]), folderName: "Delime",
                                         inCloud: state != "autoBackupLocal", turnedOnAt: .now.addingTimeInterval(-10 * 86_400))
            backup.lastSuccess = .now.addingTimeInterval(-1_800)
            if state == "autoBackupFailed" {
                backup.lastSuccess = .now.addingTimeInterval(-4 * 86_400)
                backup.lastFailure = .now.addingTimeInterval(-3_600)
            }
            Settings.autoBackup = backup
        } else if arguments.bool(forKey: "DelimeDemoData") {
            Settings.autoBackup = nil
        }
        if state == "settled" || state == "direct", let trip = firstTrip(context) {
            let ledger = Ledger(context: context)
            if state == "direct" { try? ledger.setSimplifyDebts(trip, false) }
            if state == "settled" {
                for transfer in trip.plan {
                    if let from = trip.person(transfer.from), let to = trip.person(transfer.to) {
                        _ = try? ledger.addPayment(from: from, to: to, amountMinor: transfer.amountMinor, date: .now, note: "cash", in: trip)
                    }
                }
            }
        }
        if let raw = arguments.string(forKey: "DelimeRoute"), let route = AppRoute(rawValue: raw) {
            Router.shared.open(route)
        }
    }
}
#endif
