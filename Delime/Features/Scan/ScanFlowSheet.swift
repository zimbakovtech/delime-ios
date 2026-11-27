import SwiftData
import SwiftUI

/// "Scan receipt" from the trip's add menu: scan, then the add sheet opens prefilled with the scan
/// attached; the owner confirms or fixes it and saves.
struct ScanFlowSheet: View {
    let tripID: UUID
    @Environment(Router.self) private var router
    @Query private var trips: [Trip]

    init(tripID: UUID) {
        self.tripID = tripID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
    }

    var body: some View {
        ReceiptScannerSheet(tripCurrency: trips.first?.currencyCode ?? "EUR") { scan in
            guard let trip = trips.first else { return }
            let people = trip.sortedPeople.map(\.id)
            let lastPayer = trip.purchases.max { $0.createdAt < $1.createdAt }?.payers.first?.personID
            var form = PurchaseForm(currency: trip.currencyCode, payer: lastPayer.flatMap { people.contains($0) ? $0 : nil } ?? people.first,
                                    people: people)
            form.apply(scan)
            router.prefill = form
            // After this sheet is gone, so the add sheet isn't dropped.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                router.sheet = .purchase(trip: tripID, purchase: nil)
            }
        }
    }
}
