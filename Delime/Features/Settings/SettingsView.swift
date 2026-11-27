import DelimeCore
import SwiftData
import SwiftUI

/// Settings (SPEC §5.10).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                NavigationLink(value: Destination.categories) {
                    Label("Categories", systemImage: "square.grid.2x2")
                }
            }
            Section {
                NavigationLink(value: Destination.backup) {
                    Label("Backup and data", systemImage: "externaldrive")
                }
            }
            #if DEBUG
            Section {
                NavigationLink("Developer", value: Destination.debugMenu)
            }
            #endif
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}
