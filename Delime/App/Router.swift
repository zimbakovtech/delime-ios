import Observation
import SwiftData
import SwiftUI

/// App-wide navigation state. Launch routes and opened files go through `open(_:)`.
@MainActor @Observable
final class Router {
    static let shared = Router()

    enum Sheet: Identifiable, Hashable {
        case settings
        case tripEditor(UUID?)
        /// Add (nil purchase) or edit a purchase in a trip.
        case purchase(trip: UUID, purchase: UUID?)
        case importFile(URL?)
        /// Scan a receipt, then open the add sheet prefilled.
        case scan(trip: UUID)
        var id: Self { self }
    }

    /// What a scan read, for the next add sheet; taken when it opens.
    var prefill: ReceiptScan?

    /// Full-screen presentations (DEBUG screenshots of the receipt viewer).
    enum Cover: Identifiable, Hashable {
        case receipts([String])
        var id: Self { self }
    }

    var cover: Cover?

    var path: [Destination] = []
    var settingsPath: [Destination] = []
    var sheet: Sheet?
    /// The pending undo for the last delete, shown as a toast.
    var undo: UndoItem?

    func open(_ route: AppRoute) {
        let trip = firstTrip
        switch route {
        case .trips: show([])
        case .trip: show(trip.map { [.trip($0)] } ?? [])
        case .people: show(trip.map { [.trip($0), .people($0)] } ?? [])
        case .settle, .history, .markPaid, .recordPayment: show(trip.map { [.trip($0), .settle($0)] } ?? [])
        case .person:
            // The first person who owes: the "why do I owe this?" case.
            if let trip, let person = firstDebtor(in: trip) { show([.trip(trip), .settle(trip), .person(trip: trip, person: person)]) }
        case .newTrip: sheet = .tripEditor(nil)
        case .editTrip: sheet = trip.map { .tripEditor($0) }
        case .purchase: if let trip { show([.trip(trip)]); sheet = .purchase(trip: trip, purchase: nil) }
        case .scan: if let trip { show([.trip(trip)]); sheet = .scan(trip: trip) }
        case .editPurchase:
            if let trip { show([.trip(trip)]); sheet = .purchase(trip: trip, purchase: firstPurchase(in: trip)) }
        case .receipt:
            if let trip { show([.trip(trip)]); cover = .receipts(receiptFiles(in: trip)) }
        case .settings: openSettings([])
        case .categories, .newCategory: openSettings([.categories])
        case .rates: openSettings([.exchangeRates])
        case .backup: openSettings([.backup])
        case .importFile:
            #if DEBUG
            if UserDefaults.standard.string(forKey: "DelimeDemoState") == "importFixture" {
                sheet = .importFile(DemoData.importFixture(context: DelimeContainer.shared.mainContext))
                return
            }
            #endif
            sheet = .importFile(nil)
        case .lock: break
        #if DEBUG
        case .debug: openSettings([.debugMenu])
        #else
        case .debug: break
        #endif
        }
    }

    /// A CSV opened from Files or the share sheet: Import with that file.
    func open(url: URL) {
        guard url.isFileURL else { return }
        path = []
        sheet = .importFile(url)
    }

    private func show(_ path: [Destination]) {
        sheet = nil
        self.path = path
    }

    private func openSettings(_ path: [Destination]) {
        settingsPath = path
        sheet = .settings
    }

    private var firstTrip: UUID? {
        let context = DelimeContainer.shared.mainContext
        var descriptor = FetchDescriptor<Trip>(predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.id
    }

    /// The purchase named by `-DelimePurchase <name>` (DEBUG), else the newest one with photos.
    private func firstPurchase(in tripID: UUID) -> UUID? {
        let purchases = tripPurchases(tripID)
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "DelimePurchase"), let match = purchases.first(where: { $0.name == name }) {
            return match.id
        }
        #endif
        return (purchases.first { !$0.receipts.isEmpty } ?? purchases.first)?.id
    }

    private func firstDebtor(in tripID: UUID) -> UUID? {
        let context = DelimeContainer.shared.mainContext
        let trip = try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.id == tripID })).first
        return trip.flatMap { trip in (trip.balances.first { $0.net < 0 } ?? trip.balances.first)?.personID }
    }

    private func receiptFiles(in tripID: UUID) -> [String] {
        tripPurchases(tripID).first { !$0.receipts.isEmpty }?.receipts.map(\.fileName) ?? []
    }

    private func tripPurchases(_ tripID: UUID) -> [Purchase] {
        let context = DelimeContainer.shared.mainContext
        let trip = try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.id == tripID })).first
        return trip?.purchases.sorted { $0.date > $1.date } ?? []
    }
}
