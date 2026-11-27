import DelimeCore
import Foundation
import Testing
@testable import Delime

/// A person's breakdown, the purchase row's split hint and the text shared to the group chat.
@MainActor @Suite(.serialized) struct ShareTextTests {
    private let locale = Locale(identifier: "en_US")

    /// Ana paid 90 for all three, Marko paid 30 for Marko and Eva, Eva paid Ana back 20.
    private func trip() throws -> (Ledger, Trip, [Person]) {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Thassos", currencyCode: "EUR"))
        let people = try ["Ana", "Marko", "Eva"].map { try ledger.addPerson(named: $0, to: trip) }
        let (ana, marko, eva) = (people[0], people[1], people[2])
        try ledger.addPurchase(draft(eur(9000), payers: [(ana, 9000)], splits: [(ana, 3000), (marko, 3000), (eva, 3000)], name: "Boat"), to: trip)
        try ledger.addPurchase(draft(eur(3000), payers: [(marko, 3000)], splits: [(marko, 1500), (eva, 1500)], name: "Lunch"), to: trip)
        try ledger.addPayment(from: eva, to: ana, amountMinor: 2000, date: .now, note: "cash", in: trip)
        return (ledger, trip, people)
    }

    @Test func partsAddUpToTheBalance() throws {
        let (_, trip, people) = try trip()
        for person in people {
            let balance = trip.balance(of: person.id)
            let parts = trip.parts(of: person.id)
            #expect(parts.paid.reduce(0) { $0 + $1.amountMinor } == balance.paid)
            #expect(parts.shares.reduce(0) { $0 + $1.amountMinor } == balance.share)
        }
        let eva = trip.parts(of: people[2].id)
        #expect(eva.paid.isEmpty)
        #expect(eva.shares.map(\.purchase.name).sorted() == ["Boat", "Lunch"])
        #expect(trip.payments(of: people[2].id).count == 1)
        #expect(trip.payments(of: people[1].id).isEmpty)
    }

    @Test func balanceSumSpellsOutTheArithmetic() throws {
        let (_, trip, people) = try trip()
        // Eva: paid 0, share 45, paid back 20 → owes 25.
        #expect(BalanceWords.sum(trip.balance(of: people[2].id), currency: "EUR", locale: locale)
                == "Paid €0.00 − share €45.00 + paid back €20.00 = owes €25.00")
        // Ana: paid 90, share 30, received 20 → gets back 40.
        #expect(BalanceWords.sum(trip.balance(of: people[0].id), currency: "EUR", locale: locale)
                == "Paid €90.00 − share €30.00 − received €20.00 = gets back €40.00")
    }

    @Test func settleUpTextHasThePlanAndEveryBalance() throws {
        let (_, trip, _) = try trip()
        let text = ShareText.settleUp(trip, locale: locale)
        #expect(text.hasPrefix("Thassos\n€120.00 spent\n\nWho pays whom\n"))
        #expect(text.contains("Eva pays Ana €25.00"))
        #expect(text.contains("Marko pays Ana €15.00"))
        #expect(text.contains("Ana gets back €40.00 (paid €90.00 · share €30.00 · received €20.00)"))
        #expect(text.contains("Marko owes €15.00 (paid €30.00 · share €45.00)"))
    }

    @Test func settledTripSaysSo() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Flat", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        try ledger.addPurchase(draft(eur(1000), payers: [(ana, 1000)], splits: [(ana, 1000)]), to: trip)
        let text = ShareText.settleUp(trip, locale: locale)
        #expect(text.contains("Everyone is settled"))
        #expect(text.contains("Ana settled (paid €10.00 · share €10.00)"))
    }

    @Test func personTextListsWhatTheyPaidAndShare() throws {
        let (_, trip, people) = try trip()
        let text = ShareText.person(people[2], in: trip, locale: locale)
        #expect(text.hasPrefix("Eva · Thassos\nOwes €25.00\nPaid €0.00 · share €45.00 · paid back €20.00\n"))
        #expect(!text.contains("\nPaid €0.00\n"), "no Paid list when they paid nothing")
        #expect(text.contains("Share €45.00\n"))
        #expect(text.contains("Boat · "))
        #expect(text.contains("Payments\nEva paid Ana · €20.00"))
    }

    @Test func splitHintNamesWhoSharesItWhenItIsNotEveryone() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let p = try ["Ana", "Marko", "Eva", "Ivan"].map { try ledger.addPerson(named: $0, to: trip) }
        func hint(_ splits: [Person]) throws -> String? {
            let each = Int64(1200 / splits.count)
            return try ledger.addPurchase(draft(eur(1200), payers: [(p[0], 1200)], splits: splits.map { ($0, each) }), to: trip).splitText(in: trip)
        }
        #expect(try hint(p) == nil)
        #expect(try hint([p[0], p[1], p[2]]) == "not Ivan")
        #expect(try hint([p[0], p[2]]) == "for Ana and Eva")
        #expect(try hint([p[1]]) == "for Marko")
        try ledger.addPerson(named: "Sara", to: trip)
        #expect(try hint([p[0], p[1], p[2]]) == "for 3 of 5")
    }
}
