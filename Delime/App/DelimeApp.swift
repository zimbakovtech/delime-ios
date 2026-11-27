import SwiftUI

@main
struct DelimeApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentUnavailableView("Start your first trip", systemImage: "suitcase.fill")
                    .navigationTitle("Trips")
            }
        }
    }
}
