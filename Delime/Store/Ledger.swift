import DelimeCore
import Foundation
import OSLog
import SwiftData

enum LedgerError: Error, Equatable {
    /// A purchase in another currency needs its rate to the trip's.
    case missingRate
    /// Payers or split don't add up to the amount, or the amount isn't above zero.
    case unbalanced
    /// The person is in these purchases (names; "Payment" for recorded payments).
    case personInUse([String])
    case duplicateName
}

/// The single write path (CLAUDE.md): every write runs on the main context and ends in `save()`.
/// A failed save rolls back, so "Nothing was changed" holds.
@MainActor
struct Ledger {
    let context: ModelContext
    var now: () -> Date = { .now }

    func save() throws {
        do {
            try context.save()
            Settings.lastChangeAt = now()
        } catch {
            context.rollback()
            Logger.store.error("Save failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    // MARK: - Categories

    /// The eight built-ins on first launch, found by key afterwards (a renamed one isn't added again).
    func ensureBuiltInCategories() throws {
        let existing = (try? context.fetch(FetchDescriptor<Category>())) ?? []
        let keys = Set(existing.compactMap(\.builtInKey))
        var next = (existing.map(\.sortIndex).max() ?? -1) + 1
        var inserted = false
        for builtIn in BuiltInCategory.allCases where !keys.contains(builtIn.rawValue) {
            context.insert(Category(name: builtIn.name, symbol: builtIn.symbol, colorIndex: builtIn.colorIndex,
                                    sortIndex: next, builtInKey: builtIn.rawValue))
            next += 1
            inserted = true
        }
        if inserted { try save() }
    }

    func categories(includingArchived: Bool = false) -> [Category] {
        let all = (try? context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return includingArchived ? all : all.filter { !$0.isArchived }
    }

    /// Matches a name ignoring case and surrounding spaces; an active one before an archived one.
    func category(named name: String) -> Category? {
        let key = DelimeCSV.key(name)
        guard !key.isEmpty else { return nil }
        let matches = categories(includingArchived: true).filter { DelimeCSV.key($0.name) == key }
        return matches.first { !$0.isArchived } ?? matches.first
    }

    func category(_ builtIn: BuiltInCategory) -> Category? {
        categories(includingArchived: true).first { $0.builtInKey == builtIn.rawValue }
    }

    // MARK: - Trips

    struct TripDraft: Equatable {
        var name = ""
        var type: TripType = .vacation
        var currencyCode = Settings.lastTripCurrency
        var startDate: Date?
        var endDate: Date?
        var colorIndex = 6
    }

    @discardableResult
    /// The trip and its first people in one save; a repeated name is added once.
    func addTrip(_ draft: TripDraft, people names: [String] = []) throws -> Trip {
        let trip = Trip(name: draft.name.trimmed, type: draft.type, currencyCode: draft.currencyCode, startDate: draft.startDate,
                        endDate: draft.endDate, colorIndex: draft.colorIndex, createdAt: now())
        context.insert(trip)
        for name in names where !name.trimmed.isEmpty && !trip.people.contains(where: { DelimeCSV.key($0.name) == DelimeCSV.key(name) }) {
            let person = Person(name: name.trimmed, colorIndex: Self.leastUsedColor(in: trip.people), sortIndex: trip.people.count)
            context.insert(person)
            person.trip = trip
        }
        try save()
        Settings.lastTripCurrency = draft.currencyCode
        return trip
    }

    /// The currency changes only while the trip has no purchases or payments.
    func updateTrip(_ trip: Trip, with draft: TripDraft) throws {
        trip.name = draft.name.trimmed
        trip.type = draft.type
        if !trip.currencyIsLocked { trip.currencyCode = draft.currencyCode }
        trip.startDate = draft.startDate
        trip.endDate = draft.endDate
        trip.colorIndex = draft.colorIndex
        trip.updatedAt = now()
        try save()
    }

    func setArchived(_ trip: Trip, _ archived: Bool) throws {
        trip.isArchived = archived
        trip.updatedAt = now()
        try save()
    }

    func setSimplifyDebts(_ trip: Trip, _ on: Bool) throws {
        trip.simplifyDebts = on
        try save()
    }

    /// Asked first in the UI; removes its people, purchases, payments and receipt photos.
    func deleteTrip(_ trip: Trip) throws {
        let files = trip.purchases.flatMap(\.receipts).map(\.fileName)
        remove(trip)
        try save()
        files.forEach(ReceiptStore.delete)
    }

    /// One by one: batch deletes fail on relationship inverses (Tally #29). Not saved.
    private func remove(_ trip: Trip) {
        for purchase in trip.purchases { context.delete(purchase) }
        for payment in trip.payments { context.delete(payment) }
        for person in trip.people { context.delete(person) }
        context.delete(trip)
    }

    /// Every trip and category, for delete all and restore. Not saved.
    func removeEverything() {
        for trip in (try? context.fetch(FetchDescriptor<Trip>())) ?? [] { remove(trip) }
        for category in (try? context.fetch(FetchDescriptor<Category>())) ?? [] { context.delete(category) }
    }

    // MARK: - People

    /// The palette colour fewest people in the trip have (ties: the lower index).
    static func leastUsedColor(in people: [Person]) -> Int {
        CategoryPalette.leastUsed(people.map(\.colorIndex))
    }

    @discardableResult
    func addPerson(named name: String, to trip: Trip) throws -> Person {
        let name = name.trimmed
        guard !trip.people.contains(where: { DelimeCSV.key($0.name) == DelimeCSV.key(name) }) else { throw LedgerError.duplicateName }
        let person = Person(name: name, colorIndex: Self.leastUsedColor(in: trip.people),
                            sortIndex: (trip.people.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(person)
        person.trip = trip
        trip.updatedAt = now()
        try save()
        return person
    }

    func updatePerson(_ person: Person, name: String, colorIndex: Int) throws {
        let name = name.trimmed
        if let trip = person.trip,
           trip.people.contains(where: { $0.id != person.id && DelimeCSV.key($0.name) == DelimeCSV.key(name) }) {
            throw LedgerError.duplicateName
        }
        person.name = name
        person.colorIndex = colorIndex
        person.trip?.updatedAt = now()
        try save()
    }

    /// The purchases (by name) and payments a person appears in.
    func uses(of person: Person) -> [String] {
        let purchases = (person.trip?.purchases ?? []).filter { $0.personIDs.contains(person.id) }
            .sorted { $0.date > $1.date }.map(\.name)
        let payments = person.paymentsMade.count + person.paymentsReceived.count
        return purchases + Array(repeating: String(localized: "Payment"), count: payments)
    }

    struct PersonSnapshot {
        let id: UUID, name: String, colorIndex: Int, sortIndex: Int, tripID: UUID
    }

    /// Blocked while the person is in a purchase or payment.
    func deletePerson(_ person: Person) throws -> PersonSnapshot {
        let uses = uses(of: person)
        guard uses.isEmpty else { throw LedgerError.personInUse(uses) }
        guard let trip = person.trip else { throw LedgerError.unbalanced }
        let snapshot = PersonSnapshot(id: person.id, name: person.name, colorIndex: person.colorIndex, sortIndex: person.sortIndex, tripID: trip.id)
        context.delete(person)
        trip.updatedAt = now()
        try save()
        return snapshot
    }

    func restore(_ snapshot: PersonSnapshot) throws {
        guard let trip = trip(snapshot.tripID) else { return }
        let person = Person(id: snapshot.id, name: snapshot.name, colorIndex: snapshot.colorIndex, sortIndex: snapshot.sortIndex)
        context.insert(person)
        person.trip = trip
        try save()
    }

    func trip(_ id: UUID) -> Trip? {
        try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.id == id })).first
    }

    // MARK: - Purchases

    struct PurchaseDraft: Equatable {
        var name = ""
        var amount: Money
        /// 1 unit of the purchase currency in trip currency; required when the currencies differ.
        var rateToTrip: Decimal?
        var date: Date = .now
        var note = ""
        var splitMode: SplitMode = .equal
        var payers: [Portion] = []
        var splits: [Portion] = []
        var categoryID: UUID?
        var source: PurchaseSource = .manual
        /// Receipt photo files already saved by `ReceiptStore`, in order.
        var receiptFileNames: [String] = []
    }

    /// The trip-currency total and the rate string a draft locks, or why it can't be saved.
    static func conversion(of draft: PurchaseDraft, tripCurrency: String) throws -> (rate: String?, tripAmountMinor: Int64) {
        guard draft.amount.minorUnits > 0,
              !draft.payers.isEmpty, !draft.splits.isEmpty,
              draft.payers.reduce(0, { $0 + $1.amountMinor }) == draft.amount.minorUnits,
              draft.splits.reduce(0, { $0 + $1.amountMinor }) == draft.amount.minorUnits
        else { throw LedgerError.unbalanced }
        guard draft.amount.currency != tripCurrency.uppercased() else { return (nil, draft.amount.minorUnits) }
        guard let rate = draft.rateToTrip, let converted = CurrencyConverter.convert(draft.amount, rate: rate, to: tripCurrency) else {
            throw LedgerError.missingRate
        }
        return (CurrencyConverter.rateString(rate), converted.minorUnits)
    }

    @discardableResult
    func addPurchase(_ draft: PurchaseDraft, to trip: Trip) throws -> Purchase {
        let (rate, tripAmount) = try Self.conversion(of: draft, tripCurrency: trip.currencyCode)
        let purchase = Purchase(
            name: draft.name.trimmed, amount: draft.amount, rateToTrip: rate, tripAmountMinor: tripAmount, date: draft.date,
            note: draft.note.trimmed, splitMode: draft.splitMode, payers: draft.payers, splits: draft.splits,
            category: draft.categoryID.flatMap(category(id:)) ?? category(.other), source: draft.source, createdAt: now()
        )
        context.insert(purchase)
        purchase.trip = trip
        attachReceipts(draft.receiptFileNames, to: purchase)
        trip.updatedAt = now()
        try save()
        Settings.noteCurrencyUsed(draft.amount.currency)
        return purchase
    }

    func updatePurchase(_ purchase: Purchase, with draft: PurchaseDraft) throws {
        guard let trip = purchase.trip else { return }
        let (rate, tripAmount) = try Self.conversion(of: draft, tripCurrency: trip.currencyCode)
        purchase.name = draft.name.trimmed
        purchase.amountMinor = draft.amount.minorUnits
        purchase.currencyCode = draft.amount.currency
        purchase.rateToTrip = rate
        purchase.tripAmountMinor = tripAmount
        purchase.date = draft.date
        purchase.note = draft.note.trimmed
        purchase.splitMode = draft.splitMode
        purchase.payers = draft.payers
        purchase.splits = draft.splits
        purchase.category = draft.categoryID.flatMap(category(id:)) ?? category(.other)
        // Receipts: keep the ones still listed, add new files, drop the rest (their files go with the orphans).
        let kept = Set(draft.receiptFileNames)
        for receipt in purchase.receipts where !kept.contains(receipt.fileName) { context.delete(receipt) }
        let existing = Set(purchase.receipts.map(\.fileName))
        attachReceipts(draft.receiptFileNames.filter { !existing.contains($0) }, to: purchase)
        purchase.updatedAt = now()
        trip.updatedAt = now()
        try save()
        Settings.noteCurrencyUsed(draft.amount.currency)
    }

    private func attachReceipts(_ fileNames: [String], to purchase: Purchase) {
        for (offset, name) in fileNames.enumerated() {
            let receipt = Receipt(fileName: name, createdAt: now().addingTimeInterval(Double(offset) / 1000))
            context.insert(receipt)
            receipt.purchase = purchase
        }
    }

    func category(id: UUID) -> Category? {
        try? context.fetch(FetchDescriptor<Category>(predicate: #Predicate { $0.id == id })).first
    }

    /// Everything needed to put a deleted purchase back exactly (undo). Receipt files stay on
    /// disk until the next launch's orphan sweep, so undo brings the photos back too.
    struct PurchaseSnapshot {
        let id: UUID, tripID: UUID, name: String, amount: Money, rateToTrip: String?, tripAmountMinor: Int64, date: Date
        let note: String, splitMode: SplitMode, payers: [Portion], splits: [Portion], categoryID: UUID?, source: PurchaseSource
        let createdAt: Date, receipts: [(id: UUID, fileName: String, createdAt: Date)]
    }

    func deletePurchase(_ purchase: Purchase) throws -> PurchaseSnapshot? {
        guard let trip = purchase.trip else { return nil }
        let snapshot = PurchaseSnapshot(
            id: purchase.id, tripID: trip.id, name: purchase.name, amount: purchase.amount, rateToTrip: purchase.rateToTrip,
            tripAmountMinor: purchase.tripAmountMinor, date: purchase.date, note: purchase.note, splitMode: purchase.splitMode,
            payers: purchase.payers, splits: purchase.splits, categoryID: purchase.category?.id, source: purchase.source,
            createdAt: purchase.createdAt, receipts: purchase.receipts.map { ($0.id, $0.fileName, $0.createdAt) }
        )
        context.delete(purchase)
        trip.updatedAt = now()
        try save()
        return snapshot
    }

    func restore(_ snapshot: PurchaseSnapshot) throws {
        guard let trip = trip(snapshot.tripID) else { return }
        let purchase = Purchase(
            id: snapshot.id, name: snapshot.name, amount: snapshot.amount, rateToTrip: snapshot.rateToTrip,
            tripAmountMinor: snapshot.tripAmountMinor, date: snapshot.date, note: snapshot.note, splitMode: snapshot.splitMode,
            payers: snapshot.payers, splits: snapshot.splits, category: snapshot.categoryID.flatMap(category(id:)),
            source: snapshot.source, createdAt: snapshot.createdAt
        )
        context.insert(purchase)
        purchase.trip = trip
        for item in snapshot.receipts {
            let receipt = Receipt(id: item.id, fileName: item.fileName, createdAt: item.createdAt)
            context.insert(receipt)
            receipt.purchase = purchase
        }
        trip.updatedAt = now()
        try save()
    }

    // MARK: - Payments

    @discardableResult
    func addPayment(from: Person, to: Person, amountMinor: Int64, date: Date, note: String, in trip: Trip) throws -> Payment {
        guard amountMinor > 0, from.id != to.id else { throw LedgerError.unbalanced }
        let payment = Payment(from: from, to: to, amountMinor: amountMinor, date: date, note: note.trimmed, createdAt: now())
        context.insert(payment)
        payment.trip = trip
        trip.updatedAt = now()
        try save()
        return payment
    }

    struct PaymentSnapshot {
        let id: UUID, tripID: UUID, fromID: UUID, toID: UUID, amountMinor: Int64, date: Date, note: String, createdAt: Date
    }

    func deletePayment(_ payment: Payment) throws -> PaymentSnapshot? {
        guard let trip = payment.trip, let from = payment.from, let to = payment.to else { return nil }
        let snapshot = PaymentSnapshot(id: payment.id, tripID: trip.id, fromID: from.id, toID: to.id, amountMinor: payment.amountMinor,
                                       date: payment.date, note: payment.note, createdAt: payment.createdAt)
        context.delete(payment)
        trip.updatedAt = now()
        try save()
        return snapshot
    }

    func restore(_ snapshot: PaymentSnapshot) throws {
        guard let trip = trip(snapshot.tripID), let from = trip.person(snapshot.fromID), let to = trip.person(snapshot.toID) else { return }
        let payment = Payment(id: snapshot.id, from: from, to: to, amountMinor: snapshot.amountMinor, date: snapshot.date,
                              note: snapshot.note, createdAt: snapshot.createdAt)
        context.insert(payment)
        payment.trip = trip
        trip.updatedAt = now()
        try save()
    }

    // MARK: - Delete all

    /// Every model and receipt photo; typed rates and automatic backup reset; built-in categories come back.
    func deleteAllData() throws {
        removeEverything()
        try save()
        ReceiptStore.removeOrphans(keeping: [])
        Settings.resetData()
        try ensureBuiltInCategories()
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
