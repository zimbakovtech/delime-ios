import SwiftUI

/// Settings (SPEC §5.10).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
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
