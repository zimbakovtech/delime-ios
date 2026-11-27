import Foundation

extension FixReason: Error {}

/// What "Already in Delime" compares (KICKOFF §3.6): trip (by being in that trip's set), kind,
/// minute, amount, currency, name and the people, ignoring case and order.
public struct EntryKey: Hashable, Sendable {
    public var isPayment: Bool
    public var minute: Int64
    public var amount: Money
    public var name: String
    public var payers: [String]
    public var splits: [String]

    public init(isPayment: Bool, date: Date, amount: Money, name: String, payers: [String], splits: [String]) {
        self.isPayment = isPayment
        self.minute = Int64((date.timeIntervalSince1970 / 60).rounded(.down))
        self.amount = amount
        self.name = DelimeCSV.key(name)
        self.payers = payers.map(DelimeCSV.key).sorted()
        self.splits = splits.map(DelimeCSV.key).sorted()
    }

    /// A purchase by its own amount; a payment by its trip-currency amount, the only one Delime keeps.
    public init(_ entry: ResolvedEntry, tripCurrency: String) {
        switch entry {
        case .purchase(let p):
            self.init(isPayment: false, date: p.date, amount: p.amount, name: p.name, payers: p.payers.map(\.name), splits: p.splits.map(\.name))
        case .payment(let p):
            self.init(isPayment: true, date: p.date, amount: Money(minorUnits: p.tripAmountMinor, currency: tripCurrency), name: "",
                      payers: [p.from], splits: [p.to])
        }
    }
}

/// A trip already in Delime, as the import preview needs it.
public struct ExistingTrip: Sendable {
    public var id: UUID
    public var name: String
    public var currencyCode: String
    /// In their display order.
    public var people: [PersonRef]
    public var costs: [CostShares]
    public var payments: [RecordedPayment]
    public var entryKeys: Set<EntryKey>

    public init(id: UUID, name: String, currencyCode: String, people: [PersonRef], costs: [CostShares],
                payments: [RecordedPayment], entryKeys: Set<EntryKey>) {
        self.id = id
        self.name = name
        self.currencyCode = currencyCode.uppercased()
        self.people = people
        self.costs = costs
        self.payments = payments
        self.entryKeys = entryKeys
    }
}

public struct PlannedEntry: Sendable, Identifiable {
    public var line: CSVLine
    public var result: Result<ResolvedEntry, FixReason>
    /// Same trip, kind, minute, amount, currency, name and people as something already in Delime.
    public var isDuplicate: Bool

    public var id: Int { line.id }
    public var entry: ResolvedEntry? { try? result.get() }
    public var fix: FixReason? {
        if case .failure(let reason) = result { return reason }
        return nil
    }
}

public struct PlannedTrip: Sendable, Identifiable {
    public var key: String
    public var name: String
    /// nil: a new trip.
    public var existing: ExistingTrip?
    public var type: TripType
    public var start: Date?
    public var end: Date?
    public var currencyCode: String
    public var isArchived: Bool
    /// Existing people first, then new ones in order of first appearance.
    public var people: [PersonRef]
    public var newPeople: Set<UUID>
    public var entries: [PlannedEntry]

    public var id: String { key }

    public func person(named name: String) -> PersonRef? {
        let key = DelimeCSV.key(name)
        return people.first { DelimeCSV.key($0.name) == key }
    }

    /// Counts, total and each person's balance after importing the entries in `included`,
    /// computed by the same code as Settle up.
    public func preview(including included: Set<Int>) -> TripPreview {
        var costs = existing?.costs ?? []
        var payments = existing?.payments ?? []
        var purchases = 0, paymentCount = 0
        for planned in entries where included.contains(planned.id) {
            switch planned.entry {
            case .purchase(let p)?:
                func portions(_ list: [NamedAmount]) -> [Portion] {
                    list.compactMap { item in person(named: item.name).map { Portion(personID: $0.id, amountMinor: item.amountMinor) } }
                }
                costs.append(CostShares(payers: portions(p.payers), splits: portions(p.splits), tripAmountMinor: p.tripAmountMinor))
                purchases += 1
            case .payment(let p)?:
                if let from = person(named: p.from), let to = person(named: p.to) {
                    payments.append(RecordedPayment(from: from.id, to: to.id, amountMinor: p.tripAmountMinor))
                    paymentCount += 1
                }
            case nil:
                break
            }
        }
        let total = costs.reduce(0) { $0 + $1.splits.reduce(0) { $0 + $1.amountMinor } }
        return TripPreview(
            purchases: purchases, payments: paymentCount, totalMinor: total,
            balances: SettlementService.balances(people: people.map(\.id), costs: costs, payments: payments)
        )
    }
}

public struct TripPreview: Sendable, Equatable {
    /// Purchases and payments to import (not counting what's already in the trip).
    public var purchases: Int
    public var payments: Int
    /// The trip's total after the import, in trip currency.
    public var totalMinor: Int64
    /// In the trip's people order.
    public var balances: [Balance]
}

public struct ImportPlan: Sendable {
    public var trips: [PlannedTrip]

    public var entries: [PlannedEntry] { trips.flatMap(\.entries) }

    /// What starts included: readable rows that aren't already in Delime.
    public var defaultIncluded: Set<Int> {
        Set(entries.filter { $0.entry != nil && !$0.isDuplicate }.map(\.id))
    }
}

/// Groups a Delime CSV file by trip and resolves every row against Delime's current data.
public enum ImportPlanner {
    public static func plan(
        _ lines: [CSVLine], existing: [ExistingTrip], rates: RateTable, defaultCurrency: String,
        timeZone: TimeZone = .current
    ) -> ImportPlan {
        var order: [String] = []
        var groups: [String: [CSVLine]] = [:]
        for line in lines {
            let key = line.tripKey
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(line)
        }
        let existingByKey = Dictionary(existing.map { (DelimeCSV.key($0.name), $0) }, uniquingKeysWith: { first, _ in first })

        let trips = order.map { key -> PlannedTrip in
            let lines = groups[key] ?? []
            /// The first non-empty value of a trip column wins.
            func first(_ value: (CSVLine) -> String) -> String { lines.lazy.map(value).first { !$0.isEmpty } ?? "" }
            let entryLines = lines.filter { !["trip", "person"].contains($0.normalizedKind) }
            let firstRowCurrency = entryLines.lazy.map { $0.currency.uppercased() }.first(where: CurrencyInfo.isKnown)
            let columnCurrency = first(\.tripCurrency).uppercased()
            let fileCurrency = CurrencyInfo.isKnown(columnCurrency) ? columnCurrency : firstRowCurrency
            let match = key.isEmpty ? nil : existingByKey[key]
            let currency = match?.currencyCode ?? fileCurrency ?? defaultCurrency.uppercased()

            // People: existing ones, then names from person rows and paid_by/split, in order of first appearance.
            var people = match?.people ?? []
            var known = Set(people.map { DelimeCSV.key($0.name) })
            var newPeople: Set<UUID> = []
            func meet(_ name: String) {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, known.insert(DelimeCSV.key(name)).inserted else { return }
                let person = PersonRef(id: UUID(), name: name)
                people.append(person)
                newPeople.insert(person.id)
            }
            for line in lines {
                switch line.normalizedKind {
                case "person": meet(line.name)
                case "purchase", "settlement":
                    ImportResolver.portionNames(line.paidBy).forEach(meet)
                    ImportResolver.portionNames(line.split).forEach(meet)
                default: break
                }
            }

            let context = ImportResolver.Context(
                tripCurrency: currency, fileRatesApply: match == nil || fileCurrency == match?.currencyCode,
                rates: rates, timeZone: timeZone
            )
            let entries = entryLines.map { line in
                let result = ImportResolver.resolve(line, in: context)
                let isDuplicate = (try? result.get()).map { match?.entryKeys.contains(EntryKey($0, tripCurrency: currency)) ?? false } ?? false
                return PlannedEntry(line: line, result: result, isDuplicate: isDuplicate)
            }
            return PlannedTrip(
                key: key, name: match?.name ?? first(\.trip), existing: match,
                type: TripType(rawValue: first(\.tripType).lowercased()) ?? .other,
                start: DelimeCSV.day(first(\.tripStart), timeZone: timeZone),
                end: DelimeCSV.day(first(\.tripEnd), timeZone: timeZone),
                currencyCode: currency,
                isArchived: first(\.tripStatus).lowercased() == "archived",
                people: people, newPeople: newPeople, entries: entries
            )
        }
        return ImportPlan(trips: trips)
    }
}
