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
            guard trips.first != nil else { return }
            router.prefill = scan
            // After this sheet is gone, so the add sheet isn't dropped.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                router.sheet = .purchase(trip: tripID, purchase: nil)
            }
        }
    }
}
