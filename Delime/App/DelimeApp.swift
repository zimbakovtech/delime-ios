import SwiftData
import SwiftUI

@main
struct DelimeApp: App {
    private let router = Router.shared

    init() {
        Settings.registerDefaults()
        let context = DelimeContainer.shared.mainContext
        try? Ledger(context: context).ensureBuiltInCategories()
        #if DEBUG
        DebugLaunch.apply(context: context)
        #endif
        AppMaintenance.sweepReceipts(context: context)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.brand)
                .environment(router)
                .onOpenURL { router.open(url: $0) }
        }
        .modelContainer(DelimeContainer.shared)
    }
}

enum AppMaintenance {
    /// Photo files left behind by deletes (their undo is gone after a relaunch).
    @MainActor
    static func sweepReceipts(context: ModelContext) {
        let referenced = Set(((try? context.fetch(FetchDescriptor<Receipt>())) ?? []).map(\.fileName))
        guard !DelimeContainer.loadFailed else { return }
        ReceiptStore.removeOrphans(keeping: referenced)
    }
}
