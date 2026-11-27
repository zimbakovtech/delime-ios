import DelimeCore
import Foundation
import SwiftData
import Testing
@testable import Delime

private let thassos = """
trip,trip_type,trip_start,trip_end,trip_currency,trip_status,kind,date,name,category,amount,currency,rate,paid_by,split,note
"Thassos, Greece",vacation,2026-09-09,2026-09-13,EUR,active,trip,,,,,,,,,
"Thassos, Greece",,,,,,person,,Ana,,,,,,,
"Thassos, Greece",,,,,,person,,Marko,,,,,,,
"Thassos, Greece",,,,,,person,,Eva,,,,,,,
"Thassos, Greece",,,,,,person,,Ivan,,,,,,,
"Thassos, Greece",,,,,,purchase,2026-09-09 12:20,Gas,Transport,90.00,EUR,,Marko,Ana=22.50; Marko=22.50; Eva=22.50; Ivan=22.50,
"Thassos, Greece",,,,,,purchase,2026-09-10 21:05,Dinner,Food,61.00,EUR,,Eva=40.00; Ivan=21.00,Ana; Marko; Eva; Ivan,
"Thassos, Greece",,,,,,purchase,2026-09-11 10:40,Kafe,Coffee stops,1230,MKD,0.01626,Ana,Ana; Marko,
"Thassos, Greece",,,,,,settlement,2026-09-15 10:02,,,32.27,EUR,,Eva,Marko,cash
"""

@MainActor @Suite(.serialized) struct ImportTests {
    func plan(_ ledger: Ledger, _ text: String = thassos) throws -> ImportPlan {
        ImportPlanner.plan(try DelimeCSV.parse(text), existing: ledger.existingTripsForImport(), rates: Settings.rateTable, defaultCurrency: "EUR")
    }

    @Test func rowsWithoutATripNameMakeNoTrip() throws {
        let ledger = try makeLedger()
        let text = """
        trip,kind,date,name,amount,currency,paid_by,split
        ,purchase,2026-10-10 13:05,Gas,20,EUR,Ana,Ana; Bojan
        """
        let planned = try plan(ledger, text)
        let summary = try ledger.importPlan(planned, including: Set(planned.entries.map(\.id)))
        #expect(summary == Ledger.ImportSummary())
        #expect(try ledger.context.fetch(FetchDescriptor<Trip>()).isEmpty)
    }

    @Test func importsEverythingInOneWrite() throws {
        let ledger = try makeLedger()
        let first = try plan(ledger)
        let preview = try #require(first.trips.first).preview(including: first.defaultIncluded)
        let summary = try ledger.importPlan(first, including: first.defaultIncluded)
        #expect(summary == Ledger.ImportSummary(trips: 1, purchases: 3, payments: 1))

        let trip = try #require(try ledger.context.fetch(FetchDescriptor<Trip>()).first)
        #expect(trip.name == "Thassos, Greece")
        #expect(trip.type == .vacation)
        #expect(trip.sortedPeople.map(\.name) == ["Ana", "Marko", "Eva", "Ivan"])
        #expect(trip.purchases.allSatisfy { $0.source == .imported })
        #expect(trip.balances == preview.balances, "Delime shows what the preview showed")
        let kafe = try #require(trip.purchases.first { $0.name == "Kafe" })
        #expect(kafe.rateToTrip == "0.01626")
        #expect(kafe.tripAmountMinor == 2000)
        #expect(kafe.splitMode == .equal)
        #expect(kafe.category?.name == "Coffee stops")
        #expect(kafe.category?.symbol == BuiltInCategory.customSymbol, "an unknown category becomes a custom one")
        #expect(trip.purchases.first { $0.name == "Gas" }?.category?.builtIn == .transport)
        #expect(trip.payments.first?.note == "cash")

        // The same file again: everything is already in Delime.
        let again = try plan(ledger)
        #expect(again.trips.first?.existing?.id == trip.id)
        #expect(again.entries.allSatisfy { $0.isDuplicate })
        #expect(again.defaultIncluded.isEmpty)
    }

    @Test func suggestedCategoriesReplaceOther() throws {
        let ledger = try makeLedger()
        let text = thassos.replacingOccurrences(of: ",Gas,Transport,", with: ",Gas,,")
        let plan = try plan(ledger, text)
        let gas = try #require(plan.entries.first { if case .purchase(let p)? = $0.entry { p.name == "Gas" } else { false } })
        _ = try ledger.importPlan(plan, including: plan.defaultIncluded, categories: [gas.id: "Transport"])
        let purchases = try ledger.context.fetch(FetchDescriptor<Purchase>())
        #expect(purchases.first { $0.name == "Gas" }?.category?.builtIn == .transport)
    }

    @Test func exportReadsBackTheSame() throws {
        let ledger = try makeLedger()
        let first = try plan(ledger)
        _ = try ledger.importPlan(first, including: first.defaultIncluded)
        let trips = try ledger.context.fetch(FetchDescriptor<Trip>())
        let exported = DelimeCSV.write(Ledger.exportTrips(trips))
        let reread = ImportPlanner.plan(try DelimeCSV.parse(exported), existing: [], rates: Settings.rateTable, defaultCurrency: "EUR")
        #expect(reread.entries.allSatisfy { $0.fix == nil })
        let back = try #require(reread.trips.first)
        #expect(back.preview(including: reread.defaultIncluded).balances.map(\.net) == trips[0].balances.map(\.net))
        #expect(exported.contains("\"Thassos, Greece\",vacation,2026-09-09,2026-09-13,EUR,active,trip"))
        #expect(exported.contains(",1230,MKD,0.01626,Ana=1230,Ana=615; Marko=615,"))
    }
}
