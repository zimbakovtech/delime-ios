import Foundation
import Testing
@testable import DelimeCore

/// The Flutter fixtures (`test/helpers/sample_data.dart`): John, Eve, Marc, Amy and a €10 dinner
/// that Marc and John each paid €5 of, split equally four ways.
private enum Friends {
    static let john = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!, name: "John")
    static let eve = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!, name: "Eve")
    static let marc = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!, name: "Marc")
    static let amy = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!, name: "Amy")
    static let four = [john, eve, marc, amy]
    static var fourIDs: [UUID] { four.map(\.id) }

    static func share(_ person: PersonRef, _ amount: Int64) -> Share { Share(personID: person.id, amountMinor: amount) }

    static let dinner = CostShares(
        payers: [share(marc, 500), share(john, 500)],
        splits: [share(john, 250), share(eve, 250), share(marc, 250), share(amy, 250)]
    )
}

private func net(_ balances: [Balance], _ person: PersonRef) -> Int64 {
    balances.first { $0.personID == person.id }?.net ?? .min
}

/// Applies a plan to the balances; every plan must zero them.
private func applying(_ transfers: [Transfer], to balances: [Balance]) -> [UUID: Int64] {
    var nets = Dictionary(uniqueKeysWithValues: balances.map { ($0.personID, $0.net) })
    for transfer in transfers {
        nets[transfer.from, default: 0] += transfer.amountMinor
        nets[transfer.to, default: 0] -= transfer.amountMinor
    }
    return nets
}

/// Ported from `test/services/settlement_service_test.dart`.
@Suite struct BalancesTests {
    @Test func matchesTheSpecExample() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        #expect(net(balances, Friends.john) == 250)
        #expect(net(balances, Friends.eve) == -250)
        #expect(net(balances, Friends.marc) == 250)
        #expect(net(balances, Friends.amy) == -250)
    }

    @Test func paidAndShareAreTrackedSeparately() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        let john = balances.first { $0.personID == Friends.john.id }
        #expect(john?.paid == 500)
        #expect(john?.share == 250)
        #expect((john?.net ?? 0) > 0)
    }

    @Test func includesPeopleWithNoActivityAsSettled() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [])
        #expect(balances.count == 4)
        #expect(balances.allSatisfy { $0.net == 0 })
        #expect(balances.map(\.personID) == Friends.fourIDs, "in the order given")
    }

    @Test func aPayerExcludedFromTheSplitIsAPureCreditor() {
        let gift = CostShares(payers: [Friends.share(Friends.marc, 1000)],
                              splits: [Friends.share(Friends.eve, 500), Friends.share(Friends.amy, 500)])
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [gift])
        #expect(net(balances, Friends.marc) == 1000)
        #expect(net(balances, Friends.eve) == -500)
        #expect(net(balances, Friends.amy) == -500)
        #expect(net(balances, Friends.john) == 0)
    }

    @Test func recordedPaymentsReduceBalances() {
        let payment = RecordedPayment(from: Friends.eve.id, to: Friends.marc.id, amountMinor: 250)
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner], payments: [payment])
        #expect(net(balances, Friends.eve) == 0)
        #expect(net(balances, Friends.marc) == 0)
        #expect(net(balances, Friends.john) == 250)
        #expect(net(balances, Friends.amy) == -250)
        #expect(SettlementService.toSettle(balances) == 250)
        let partial = RecordedPayment(from: Friends.amy.id, to: Friends.john.id, amountMinor: 100)
        let after = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner], payments: [payment, partial])
        #expect(net(after, Friends.amy) == -150)
        #expect(net(after, Friends.john) == 150)
    }
}

@Suite struct SimplifiedPlanTests {
    @Test func specExampleSettlesInTwoTransactions() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        let plan = SettlementService.simplifiedPlan(balances)
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.amountMinor == 250 })
        for transfer in plan {
            #expect([Friends.eve.id, Friends.amy.id].contains(transfer.from))
            #expect([Friends.john.id, Friends.marc.id].contains(transfer.to))
        }
    }

    /// The README example with the Android load order (by name): Amy pays John, Eve pays Marc.
    @Test func readmeExampleWithTheNameTieBreak() {
        let plan = SettlementService.plan(people: Friends.four, costs: [Friends.dinner], payments: [], simplify: true)
        #expect(plan == [
            Transfer(from: Friends.amy.id, to: Friends.john.id, amountMinor: 250),
            Transfer(from: Friends.eve.id, to: Friends.marc.id, amountMinor: 250),
        ])
    }

    @Test func nothingWhenEveryoneIsAlreadyBalanced() {
        let even = CostShares(payers: [Friends.share(Friends.john, 200), Friends.share(Friends.eve, 200)],
                              splits: [Friends.share(Friends.john, 200), Friends.share(Friends.eve, 200)])
        let balances = SettlementService.balances(people: [Friends.john.id, Friends.eve.id], costs: [even])
        #expect(SettlementService.simplifiedPlan(balances).isEmpty)
    }

    @Test func oneCreditorManyDebtorsNeedsNMinusOneTransactions() {
        let lunch = CostShares(payers: [Friends.share(Friends.john, 3000)],
                               splits: [Friends.share(Friends.john, 1000), Friends.share(Friends.eve, 1000), Friends.share(Friends.marc, 1000)])
        let balances = SettlementService.balances(people: [Friends.john.id, Friends.eve.id, Friends.marc.id], costs: [lunch])
        let plan = SettlementService.simplifiedPlan(balances)
        #expect(plan.count == 2)
        #expect(plan.allSatisfy { $0.to == Friends.john.id && $0.amountMinor == 1000 })
    }

    @Test func neverMoreThanCreditorsPlusDebtorsMinusOne() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        let involved = balances.filter { $0.net != 0 }.count
        #expect(SettlementService.simplifiedPlan(balances).count <= involved - 1)
    }

    @Test func amountsConserveMoney() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        let moved = SettlementService.simplifiedPlan(balances).reduce(0) { $0 + $1.amountMinor }
        #expect(moved == SettlementService.toSettle(balances))
    }

    @Test func emptyInputProducesNoTransfers() {
        #expect(SettlementService.simplifiedPlan([]).isEmpty)
        #expect(SettlementService.simplifiedPlan(SettlementService.balances(people: [], costs: [])).isEmpty)
    }

    @Test func applyingThePlanZeroesEveryBalance() {
        let balances = SettlementService.balances(people: Friends.fourIDs, costs: [Friends.dinner])
        #expect(applying(SettlementService.simplifiedPlan(balances), to: balances).values.allSatisfy { $0 == 0 })
    }

    /// Ties keep the current order each round (Dart's stable sort), not name order: after Bo pays
    /// Zed, Zed's 500 ties Ana's 500 and Zed stays ahead because he was ahead in the last round.
    @Test func tiesKeepTheCurrentOrderAcrossRounds() {
        let ana = PersonRef(id: UUID(), name: "Ana"), zed = PersonRef(id: UUID(), name: "Zed")
        let bo = PersonRef(id: UUID(), name: "Bo"), cy = PersonRef(id: UUID(), name: "Cy"), dan = PersonRef(id: UUID(), name: "Dan")
        let costs = [
            CostShares(payers: [Share(personID: ana.id, amountMinor: 500), Share(personID: zed.id, amountMinor: 1000)],
                       splits: [Share(personID: bo.id, amountMinor: 500), Share(personID: cy.id, amountMinor: 500),
                                Share(personID: dan.id, amountMinor: 500)]),
        ]
        let plan = SettlementService.plan(people: [zed, dan, cy, ana, bo], costs: costs, payments: [], simplify: true)
        #expect(plan == [
            Transfer(from: bo.id, to: zed.id, amountMinor: 500),
            Transfer(from: cy.id, to: zed.id, amountMinor: 500),
            Transfer(from: dan.id, to: ana.id, amountMinor: 500),
        ])

        // Zed +1000 and Ana +600 against Cy −1200 and Bo −400: after Cy pays Zed 1000, Cy owes 200;
        // Ana 600 then Bo 400 / Cy 200 by amount.
        let costs2 = [
            CostShares(payers: [Share(personID: ana.id, amountMinor: 600), Share(personID: zed.id, amountMinor: 1000)],
                       splits: [Share(personID: bo.id, amountMinor: 400), Share(personID: cy.id, amountMinor: 1200)]),
        ]
        let plan2 = SettlementService.plan(people: [zed, cy, ana, bo], costs: costs2, payments: [], simplify: true)
        #expect(plan2 == [
            Transfer(from: cy.id, to: zed.id, amountMinor: 1000),
            Transfer(from: bo.id, to: ana.id, amountMinor: 400),
            Transfer(from: cy.id, to: ana.id, amountMinor: 200),
        ])
    }
}

@Suite struct DirectPlanTests {
    /// From `app_state_test.dart`: John pays a lunch for John, Eve and Marc; Eve pays a taxi for Eve and Marc.
    let john = PersonRef(id: UUID(), name: "John"), eve = PersonRef(id: UUID(), name: "Eve"), marc = PersonRef(id: UUID(), name: "Marc")
    var costs: [CostShares] {
        [
            CostShares(payers: [Share(personID: john.id, amountMinor: 900)],
                       splits: [Share(personID: john.id, amountMinor: 300), Share(personID: eve.id, amountMinor: 300), Share(personID: marc.id, amountMinor: 300)]),
            CostShares(payers: [Share(personID: eve.id, amountMinor: 400)],
                       splits: [Share(personID: eve.id, amountMinor: 200), Share(personID: marc.id, amountMinor: 200)]),
        ]
    }

    @Test func simplifyToggleSwitchesBetweenMinimizerAndDirectPairs() {
        let people = [john, eve, marc]
        let balances = SettlementService.balances(people: people.map(\.id), costs: costs)
        let simplified = SettlementService.plan(people: people, costs: costs, payments: [], simplify: true)
        let direct = SettlementService.plan(people: people, costs: costs, payments: [], simplify: false)
        #expect(applying(simplified, to: balances).values.allSatisfy { $0 == 0 })
        #expect(applying(direct, to: balances).values.allSatisfy { $0 == 0 })
        // Direct keeps Marc → Eve separate; simplified reroutes through John.
        #expect(direct.contains { $0.from == marc.id && $0.to == eve.id })
        #expect(direct == [
            Transfer(from: eve.id, to: john.id, amountMinor: 300),
            Transfer(from: marc.id, to: john.id, amountMinor: 300),
            Transfer(from: marc.id, to: eve.id, amountMinor: 200),
        ])
        #expect(simplified.count == 2)
    }

    @Test func nettedOnlyBetweenTheTwoPeople() {
        // John pays €10 for Eve; Eve pays €4 for John → Eve pays John €6.
        let costs = [
            CostShares(payers: [Share(personID: john.id, amountMinor: 1000)], splits: [Share(personID: eve.id, amountMinor: 1000)]),
            CostShares(payers: [Share(personID: eve.id, amountMinor: 400)], splits: [Share(personID: john.id, amountMinor: 400)]),
        ]
        let plan = SettlementService.directPlan(order: [eve.id, john.id], costs: costs)
        #expect(plan == [Transfer(from: eve.id, to: john.id, amountMinor: 600)])
    }

    @Test func recordedPaymentsReduceThePairsDebt() {
        let payment = RecordedPayment(from: marc.id, to: eve.id, amountMinor: 150)
        let plan = SettlementService.plan(people: [john, eve, marc], costs: costs, payments: [payment], simplify: false)
        #expect(plan.contains(Transfer(from: marc.id, to: eve.id, amountMinor: 50)))
        let paidInFull = RecordedPayment(from: marc.id, to: eve.id, amountMinor: 200)
        let plan2 = SettlementService.plan(people: [john, eve, marc], costs: costs, payments: [paidInFull], simplify: false)
        #expect(!plan2.contains { $0.from == marc.id && $0.to == eve.id })
    }

    @Test func emptyWithoutPurchases() {
        #expect(SettlementService.directPlan(order: [john.id], costs: []).isEmpty)
    }
}

/// The logic behind `app_state_test.dart`'s settle-up cases, on DelimeCore directly.
@Suite struct SettleUpFlowTests {
    let john = PersonRef(id: UUID(), name: "John"), eve = PersonRef(id: UUID(), name: "Eve")
    var dinner: CostShares {
        CostShares(payers: [Share(personID: john.id, amountMinor: 1000)],
                   splits: [Share(personID: john.id, amountMinor: 500), Share(personID: eve.id, amountMinor: 500)])
    }

    @Test func markingSettledRecordsAPaymentAndZeroesBalances() {
        let suggestion = SettlementService.plan(people: [john, eve], costs: [dinner], payments: [], simplify: true)
        #expect(suggestion == [Transfer(from: eve.id, to: john.id, amountMinor: 500)])
        let recorded = suggestion.map { RecordedPayment(from: $0.from, to: $0.to, amountMinor: $0.amountMinor) }
        #expect(SettlementService.plan(people: [john, eve], costs: [dinner], payments: recorded, simplify: true).isEmpty)
        #expect(SettlementService.balances(people: [john.id, eve.id], costs: [dinner], payments: recorded).allSatisfy { $0.net == 0 })
    }

    @Test func deletingASettlementRestoresTheOutstandingBalance() {
        let recorded = [RecordedPayment(from: eve.id, to: john.id, amountMinor: 500)]
        #expect(SettlementService.plan(people: [john, eve], costs: [dinner], payments: recorded, simplify: false).isEmpty)
        #expect(SettlementService.plan(people: [john, eve], costs: [dinner], payments: [], simplify: false).count == 1)
    }

    @Test func summaryTracksOutstandingAmount() {
        let balances = SettlementService.balances(people: [john.id, eve.id], costs: [dinner])
        #expect(SettlementService.toSettle(balances) == 500)
    }
}

@Suite struct NameOrderTests {
    @Test func foldsASCIIOnlyLikeSQLiteNocase() {
        #expect(NameOrder.compare("amy", "Bob") < 0)
        #expect(NameOrder.compare("Amy", "amy") == 0)
        #expect(NameOrder.compare("Ana", "Ana 2") < 0)
        #expect(NameOrder.compare("Zoran", "Ана") < 0, "Cyrillic sorts after Latin by bytes")
        // NOCASE doesn't fold Cyrillic: "А" (D0 90) sorts before "а" (D0 B0) and before "Б" (D0 91).
        #expect(NameOrder.compare("Ана", "ана") < 0)
        #expect(NameOrder.compare("ана", "Борис") > 0)
    }

    @Test func tiesBreakByID() {
        let a = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Ana")
        let b = PersonRef(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "ana")
        #expect(NameOrder.sorted([a, b]).map(\.id) == [b.id, a.id])
    }
}
