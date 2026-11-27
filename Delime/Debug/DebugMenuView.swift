#if DEBUG
import SwiftData
import SwiftUI

/// DEBUG only (SPEC §5.11).
struct DebugMenuView: View {
    @Environment(\.modelContext) private var context
    @State private var done: String?
    @State private var fixture: Fixture?

    private struct Fixture: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        List {
            Section {
                Button("Seed demo data") {
                    DemoData.reseed(context: context)
                    done = "Seeded 3 trips."
                }
                Button("Import the CSV test fixture") { fixture = DemoData.importFixture(context: context).map(Fixture.init) }
                Button("Wipe data", role: .destructive) {
                    try? Ledger(context: context).deleteAllData()
                    done = "Wiped."
                }
            } footer: {
                if let done { Text(verbatim: done) }
            }
        }
        .sheet(item: $fixture) { ImportSheet(url: $0.url) }
        .navigationTitle("Developer")
    }
}
#endif
