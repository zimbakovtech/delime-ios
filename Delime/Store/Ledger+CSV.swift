import DelimeCore
import Foundation
import SwiftData

/// CSV import and export (SPEC §5.7).
extension Ledger {
    /// Every trip as the import planner needs it, with what's already there for duplicates.
    func existingTripsForImport() -> [ExistingTrip] {
        let trips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        return trips.map { trip in
            let names = Dictionary(trip.people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            var keys = Set<EntryKey>()
            for purchase in trip.purchases {
                keys.insert(EntryKey(isPayment: false, date: purchase.date, amount: purchase.amount, name: purchase.name,
                                     payers: purchase.payers.compactMap { names[$0.personID] },
                                     splits: purchase.splits.compactMap { names[$0.personID] }))
            }
            for payment in trip.payments {
                keys.insert(EntryKey(isPayment: true, date: payment.date, amount: payment.amount, name: "", // trip currency
                                     payers: [payment.from?.name ?? ""], splits: [payment.to?.name ?? ""]))
            }
            return ExistingTrip(id: trip.id, name: trip.name, currencyCode: trip.currencyCode,
                                people: trip.sortedPeople.map { PersonRef(id: $0.id, name: $0.name) },
                                costs: trip.costs, payments: trip.recordedPayments, entryKeys: keys)
        }
    }

    struct ImportSummary: Equatable {
        var trips = 0
        var purchases = 0
        var payments = 0
    }

    /// Saves the included rows in one write with source Imported. New trips and people are created
    /// with the planner's ids; a category name that isn't in Delime becomes a custom category (`tag.fill`).
    /// `categories` overrides a row's category (a suggestion the owner kept).
    func importPlan(_ plan: ImportPlan, including included: Set<Int>, categories overrides: [Int: String] = [:]) throws -> ImportSummary {
        var summary = ImportSummary()
        var createdCategories: [String: Category] = [:] // found ones too, so each name is fetched once
        func category(named name: String) -> Category? {
            let key = DelimeCSV.key(name)
            if let known = createdCategories[key] { return known }
            if let found = self.category(named: name) {
                createdCategories[key] = found
                return found
            }
            guard !key.isEmpty else { return self.category(.other) }
            let all = categories(includingArchived: true)
            let made = Category(name: name.trimmed, symbol: BuiltInCategory.customSymbol, colorIndex: all.count % CategoryPalette.count,
                                sortIndex: (all.map(\.sortIndex).max() ?? -1) + 1 + createdCategories.count)
            context.insert(made)
            createdCategories[key] = made
            return made
        }

        for planned in plan.trips {
            let entries = planned.entries.filter { included.contains($0.id) && $0.entry != nil }
            let target: Trip
            if let existing = planned.existing {
                guard !entries.isEmpty || !planned.newPeople.isEmpty, let found = trip(existing.id) else { continue }
                target = found
            } else {
                // Nothing picked (or only rows without a trip name): no empty trip.
                guard !entries.isEmpty else { continue }
                target = Trip(name: planned.name.trimmed, type: planned.type, currencyCode: planned.currencyCode,
                              startDate: planned.start, endDate: planned.end, colorIndex: summary.trips % CategoryPalette.count,
                              isArchived: planned.isArchived, createdAt: now())
                context.insert(target)
            }
            summary.trips += 1

            var people = Dictionary(target.people.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var sortIndex = (target.people.map(\.sortIndex).max() ?? -1) + 1
            for ref in planned.people where planned.newPeople.contains(ref.id) {
                let person = Person(id: ref.id, name: ref.name, colorIndex: Self.leastUsedColor(in: Array(people.values)), sortIndex: sortIndex)
                sortIndex += 1
                context.insert(person)
                person.trip = target
                people[ref.id] = person
            }
            func person(_ name: String) -> Person? { planned.person(named: name).flatMap { people[$0.id] } }

            for planned in entries {
                switch planned.entry {
                case .purchase(let row)?:
                    func portions(_ items: [NamedAmount]) -> [Portion] {
                        items.compactMap { item in person(item.name).map { Portion(personID: $0.id, amountMinor: item.amountMinor) } }
                    }
                    let purchase = Purchase(
                        name: row.name, amount: row.amount, rateToTrip: row.rate.map(CurrencyConverter.rateString),
                        tripAmountMinor: row.tripAmountMinor, date: row.date, note: row.note, splitMode: row.splitMode,
                        payers: portions(row.payers), splits: portions(row.splits),
                        category: category(named: overrides[planned.id] ?? row.category), source: .imported, createdAt: now()
                    )
                    context.insert(purchase)
                    purchase.trip = target
                    summary.purchases += 1
                case .payment(let row)?:
                    guard let from = person(row.from), let to = person(row.to) else { continue }
                    let payment = Payment(from: from, to: to, amountMinor: row.tripAmountMinor, date: row.date, note: row.note, createdAt: now())
                    context.insert(payment)
                    payment.trip = target
                    summary.payments += 1
                case nil:
                    break
                }
            }
            target.updatedAt = now()
        }
        try save()
        return summary
    }

    /// Trips as Delime CSV writes them: purchases and payments oldest first.
    static func exportTrips(_ trips: [Trip]) -> [ExportTrip] {
        trips.map { trip in
            let names = Dictionary(trip.people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            func named(_ portions: [Portion]) -> [NamedAmount] {
                portions.map { NamedAmount(name: names[$0.personID] ?? "", amountMinor: $0.amountMinor) }
            }
            var entries: [(Date, Date, ResolvedEntry)] = trip.purchases.map { purchase in
                (purchase.date, purchase.createdAt, .purchase(ImportedPurchase(
                    date: purchase.date, name: purchase.name, category: purchase.category?.name ?? BuiltInCategory.other.name,
                    amount: purchase.amount, rate: purchase.rateToTrip.flatMap(CurrencyConverter.parseRate),
                    tripAmountMinor: purchase.tripAmountMinor, payers: named(purchase.payers), splits: named(purchase.splits),
                    splitMode: purchase.splitMode, note: purchase.note
                )))
            }
            entries += trip.payments.map { payment in
                (payment.date, payment.createdAt, .payment(ImportedPayment(
                    date: payment.date, amount: payment.amount, rate: nil, tripAmountMinor: payment.amountMinor,
                    from: payment.from?.name ?? "", to: payment.to?.name ?? "", note: payment.note
                )))
            }
            entries.sort { ($0.0, $0.1) < ($1.0, $1.1) }
            return ExportTrip(name: trip.name, type: trip.type, start: trip.startDate, end: trip.endDate, currencyCode: trip.currencyCode,
                              isArchived: trip.isArchived, people: trip.sortedPeople.map(\.name), entries: entries.map(\.2))
        }
    }
}
