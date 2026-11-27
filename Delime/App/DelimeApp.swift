import SwiftData
import SwiftUI
import UserNotifications

@main
struct DelimeApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let router = Router.shared

    init() {
        Settings.registerDefaults()
        let context = DelimeContainer.shared.mainContext
        try? Ledger(context: context).ensureBuiltInCategories()
        #if DEBUG
        DebugLaunch.apply(context: context)
        #endif
        AppMaintenance.sweepReceipts(context: context)
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.brand)
                .environment(router)
                .onOpenURL { router.open(url: $0) }
        }
        .modelContainer(DelimeContainer.shared)
        .onChange(of: scenePhase, initial: true) { _, phase in
            #if DEBUG
            // The demo backup states use a placeholder folder; a real run would record a failure.
            if DebugLaunch.state?.hasPrefix("autoBackup") == true { return }
            #endif
            switch phase {
            case .active: Task { await AutoBackup.runIfDue() }
            case .background: AutoBackup.runOnBackground()
            default: break
            }
        }
    }
}

enum AppMaintenance {
    /// Photo files left behind by deletes (their undo is gone after a relaunch).
    @MainActor
    static func sweepReceipts(context: ModelContext) {
        // A failed fetch must not read as "no receipts", which would delete every photo.
        guard !DelimeContainer.loadFailed, let receipts = try? context.fetch(FetchDescriptor<Receipt>()) else { return }
        ReceiptStore.removeOrphans(keeping: Set(receipts.map(\.fileName)))
    }
}
