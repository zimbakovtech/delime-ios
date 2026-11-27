#if DEBUG
import SwiftData
import SwiftUI

/// DEBUG only (SPEC §5.11).
struct DebugMenuView: View {
    @Environment(\.modelContext) private var context
    @State private var done: String?

    var body: some View {
        List {
            Section {
                Button("Seed demo data") {
                    DemoData.reseed(context: context)
                    done = "Seeded 3 trips."
                }
                Button("Wipe data", role: .destructive) {
                    try? Ledger(context: context).deleteAllData()
                    done = "Wiped."
                }
            } footer: {
                if let done { Text(verbatim: done) }
            }
        }
        .navigationTitle("Developer")
    }
}
#endif
