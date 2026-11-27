import DelimeCore
import Foundation
import SwiftData
import Testing
@testable import Delime

@MainActor @Suite(.serialized) struct LedgerTests {
    @Test func builtInCategoriesAreTheFlutterEightOnce() throws {
        let ledger = try makeLedger()
        try ledger.ensureBuiltInCategories()
        let names = ledger.categories().map(\.name)
        #expect(names == ["Food", "Drinks", "Transport", "Accommodation", "Groceries", "Activities", "Shopping", "Other"])
        // A renamed built-in isn't added again.
        ledger.category(.food)?.name = "Eating"
        try ledger.ensureBuiltInCategories()
        #expect(ledger.categories().count == 8)
        #expect(ledger.category(named: " eating ")?.builtIn == .food)
    }

    @Test func peopleGetTheLeastUsedColourAndUniqueNames() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: " Thassos ", currencyCode: "EUR"))
        #expect(trip.name == "Thassos")
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        let marko = try ledger.addPerson(named: "Marko", to: trip)
        #expect(ana.colorIndex == 0 && marko.colorIndex == 1)
        #expect(marko.sortIndex == 1)
        #expect(throws: LedgerError.duplicateName) { try ledger.addPerson(named: "ana", to: trip) }
        #expect(Person(name: "Ivan Petrov Ilievski", colorIndex: 0, sortIndex: 0).initials == "II")
        #expect(Person(name: "eva", colorIndex: 0, sortIndex: 0).initials == "E")
    }

    @Test func purchasesInTheTripCurrency() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        let purchase = try ledger.addPurchase(draft(eur(1000), payers: [(ana, 1000)], splits: [(ana, 500), (marko, 500)]), to: trip)
        #expect(purchase.tripAmountMinor == 1000)
        #expect(purchase.rateToTrip == nil)
        #expect(purchase.category?.builtIn == .other, "no category means Other")
        #expect(trip.balances.map(\.net) == [500, -500])
        #expect(trip.toSettle == eur(500))
        #expect(trip.currencyIsLocked)
        // The currency can't change any more.
        try ledger.updateTrip(trip, with: .init(name: "Trip", currencyCode: "USD"))
        #expect(trip.currencyCode == "EUR")
    }

    @Test func foreignPurchasesLockTheirRate() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let people = try ["Ana", "Marko", "Eva"].map { try ledger.addPerson(named: $0, to: trip) }
        let mkd = Money(minorUnits: 1000, currency: "MKD")
        #expect(throws: LedgerError.missingRate) {
            try ledger.addPurchase(draft(mkd, payers: [(people[0], 1000)], splits: [(people[0], 334), (people[1], 333), (people[2], 333)]), to: trip)
        }
        let rate = try #require(RateTable(home: "MKD", rates: ["EUR": Decimal(string: "61.5")!]).rate(from: "MKD", to: "EUR"))
        let purchase = try ledger.addPurchase(draft(mkd, payers: [(people[0], 1000)], splits: [(people[0], 334), (people[1], 333), (people[2], 333)],
                                                    rate: rate), to: trip)
        #expect(purchase.rateToTrip == "0.0162601626")
        #expect(purchase.tripAmountMinor == 1626)
        #expect(purchase.costShares.splits.map(\.amountMinor) == [543, 542, 541])
        #expect(trip.balances.reduce(0) { $0 + $1.net } == 0)
    }

    @Test func unbalancedDraftsAreRefused() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        #expect(throws: LedgerError.unbalanced) { try ledger.addPurchase(draft(eur(1000), payers: [(ana, 900)], splits: [(ana, 1000)]), to: trip) }
        #expect(throws: LedgerError.unbalanced) { try ledger.addPurchase(draft(eur(0), payers: [], splits: []), to: trip) }
        #expect(trip.purchases.isEmpty)
    }

    @Test func deletingAPersonInUseIsBlockedWithTheirPurchases() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        let eva = try ledger.addPerson(named: "Eva", to: trip)
        try ledger.addPurchase(draft(eur(1000), payers: [(ana, 1000)], splits: [(marko, 1000)], name: "Taxi"), to: trip)
        try ledger.addPayment(from: marko, to: ana, amountMinor: 200, date: .now, note: "", in: trip)
        #expect(throws: LedgerError.personInUse(["Taxi", "Payment"])) { try ledger.deletePerson(marko) }
        let snapshot = try ledger.deletePerson(eva)
        #expect(trip.people.count == 2)
        try ledger.restore(snapshot)
        #expect(trip.sortedPeople.map(\.name) == ["Ana", "Marko", "Eva"])
    }

    @Test func deleteAndUndoAPurchase() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        var withReceipt = draft(eur(1000), payers: [(ana, 1000)], splits: [(ana, 500), (marko, 500)])
        withReceipt.receiptFileNames = ["\(UUID().uuidString).jpg"]
        withReceipt.categoryID = ledger.category(.food)?.id
        let purchase = try ledger.addPurchase(withReceipt, to: trip)
        let id = purchase.id
        let snapshot = try #require(try ledger.deletePurchase(purchase))
        #expect(trip.purchases.isEmpty)
        #expect(trip.balances.allSatisfy { $0.net == 0 })
        try ledger.restore(snapshot)
        let restored = try #require(trip.purchases.first)
        #expect(restored.id == id)
        #expect(restored.receipts.map(\.fileName) == withReceipt.receiptFileNames)
        #expect(restored.category?.builtIn == .food)
        #expect(trip.balances.map(\.net) == [500, -500])
    }

    @Test func paymentsReduceBalancesAndUndo() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        try ledger.addPurchase(draft(eur(1000), payers: [(ana, 1000)], splits: [(ana, 500), (marko, 500)]), to: trip)
        #expect(trip.plan == [Transfer(from: marko.id, to: ana.id, amountMinor: 500)])
        let payment = try ledger.addPayment(from: marko, to: ana, amountMinor: 500, date: .now, note: "cash", in: trip)
        #expect(trip.plan.isEmpty)
        let snapshot = try #require(try ledger.deletePayment(payment))
        #expect(trip.plan.count == 1)
        try ledger.restore(snapshot)
        #expect(trip.plan.isEmpty)
        #expect(throws: LedgerError.unbalanced) { try ledger.addPayment(from: ana, to: ana, amountMinor: 1, date: .now, note: "", in: trip) }
    }

    @Test func deletingATripTakesEverythingWithIt() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        try ledger.addPurchase(draft(eur(1000), payers: [(ana, 1000)], splits: [(marko, 1000)]), to: trip)
        try ledger.addPayment(from: marko, to: ana, amountMinor: 100, date: .now, note: "", in: trip)
        try ledger.deleteTrip(trip)
        let context = ledger.context
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Person>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Purchase>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Payment>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Delime.Category>()) == 8, "categories are shared by all trips")
    }

    @Test func demoDataUsesEverySplitModeAndBalances() throws {
        let ledger = try makeLedger()
        try DemoData.seed(ledger, withPhotos: false)
        let trips = try ledger.context.fetch(FetchDescriptor<Trip>())
        #expect(trips.count == 3)
        #expect(trips.filter(\.isArchived).map(\.name) == ["New York"])
        let purchases = trips.flatMap(\.purchases)
        #expect(Set(purchases.map(\.splitMode)) == Set(SplitMode.allCases))
        #expect(purchases.contains { $0.payers.count > 1 })
        #expect(purchases.contains { $0.isConverted })
        #expect(trips.allSatisfy { !$0.payments.isEmpty })
        for trip in trips { #expect(trip.balances.reduce(0) { $0 + $1.net } == 0, "\(trip.name)") }
    }
}

@MainActor @Suite(.serialized) struct SettleUpLedgerTests {
    @Test func simplifyDebtsIsRememberedPerTrip() throws {
        let ledger = try makeLedger()
        let first = try ledger.addTrip(.init(name: "One", currencyCode: "EUR"))
        let second = try ledger.addTrip(.init(name: "Two", currencyCode: "EUR"))
        #expect(first.simplifyDebts && second.simplifyDebts, "on by default")
        try ledger.setSimplifyDebts(first, false)
        #expect(!first.simplifyDebts)
        #expect(second.simplifyDebts)
    }

    @Test func aPartialPaymentLeavesTheRestInThePlan() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        try ledger.addPurchase(draft(eur(2000), payers: [(ana, 2000)], splits: [(ana, 1000), (marko, 1000)]), to: trip)
        try ledger.addPayment(from: marko, to: ana, amountMinor: 400, date: .now, note: "cash", in: trip)
        #expect(trip.plan == [Transfer(from: marko.id, to: ana.id, amountMinor: 600)])
        #expect(trip.toSettle == eur(600))
        #expect(trip.balances.map(\.net) == [600, -600])
    }
}
