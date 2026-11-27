import DelimeCore
import Foundation
import SwiftData
@testable import Delime

@MainActor
func makeLedger() throws -> Ledger {
    let container = try DelimeContainer.make(inMemory: true)
    containers.append(container) // keep it alive for the test
    let ledger = Ledger(context: container.mainContext)
    try ledger.ensureBuiltInCategories()
    return ledger
}

@MainActor private var containers: [ModelContainer] = []

@MainActor
func draft(_ amount: Money, payers: [(Person, Int64)], splits: [(Person, Int64)], rate: Decimal? = nil, name: String = "Dinner") -> Ledger.PurchaseDraft {
    var draft = Ledger.PurchaseDraft(amount: amount)
    draft.name = name
    draft.rateToTrip = rate
    draft.payers = payers.map { Portion(personID: $0.0.id, amountMinor: $0.1) }
    draft.splits = splits.map { Portion(personID: $0.0.id, amountMinor: $0.1) }
    return draft
}

func eur(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: "EUR") }
