import SwiftData
import SwiftUI

/// The home screen: the list of trips.
struct TripsView: View {
    @Environment(Router.self) private var router
    @Query(sort: \Trip.updatedAt, order: .reverse) private var trips: [Trip]

    var body: some View {
        List(trips) { trip in
            NavigationLink(value: Destination.trip(trip.id)) {
                Text(trip.name)
            }
        }
        .overlay {
            if trips.isEmpty {
                ContentUnavailableView("Start your first trip", systemImage: "suitcase.fill")
            }
        }
        .navigationTitle("Trips")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { router.sheet = .settings }
            }
        }
    }
}
