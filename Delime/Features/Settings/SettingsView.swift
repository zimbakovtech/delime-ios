import DelimeCore
import SwiftData
import SwiftUI

/// Settings (SPEC §5.10).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Trip.createdAt) private var trips: [Trip]
    @State private var importing = false

    var body: some View {
        List {
            Section {
                NavigationLink(value: Destination.categories) {
                    Label("Categories", systemImage: "square.grid.2x2")
                }
            }
            Section("Backup and data") {
                Button("Import CSV", systemImage: "square.and.arrow.down") { importing = true }
                if !trips.isEmpty {
                    ShareLink(item: CSVExportFile(trips: trips, single: false), preview: SharePreview(DelimeCSV.fileName())) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
            #if DEBUG
            Section {
                NavigationLink("Developer", value: Destination.debugMenu)
            }
            #endif
        }
        .sheet(isPresented: $importing) { ImportSheet(url: nil) }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}
