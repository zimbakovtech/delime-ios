import Foundation

/// Every screen reachable with `-DelimeRoute <route>` (DEBUG screenshots). Routes that need a trip
/// open the first active trip (the most recently changed).
enum AppRoute: String, CaseIterable, Sendable {
    case trips, trip, newTrip, editTrip, people, person, settle, history, markPaid, recordPayment
    case purchase, editPurchase, receipt, scan
    case settings, categories, newCategory, rates, backup
    case importFile = "import"
    case lock, debug
}

/// Pushed screens: the trips stack and the Settings sheet's stack.
enum Destination: Hashable {
    case trip(UUID)
    case people(UUID)
    case person(trip: UUID, person: UUID)
    case settle(UUID)
    case categories
    case exchangeRates
    case backup
    case debugMenu
}
