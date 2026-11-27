import DelimeCore
import Foundation
import SwiftData

/// One ledger: its people, purchases and recorded payments, deleted with it.
@Model
final class Trip {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String
    var currencyCode: String
    var startDate: Date?
    var endDate: Date?
    var colorIndex: Int
    var isArchived: Bool
    /// "Simplify debts", remembered per trip.
    var simplifyDebts: Bool = true
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \Person.trip) var people: [Person] = []
    @Relationship(deleteRule: .cascade, inverse: \Purchase.trip) var purchases: [Purchase] = []
    @Relationship(deleteRule: .cascade, inverse: \Payment.trip) var payments: [Payment] = []

    init(id: UUID = UUID(), name: String, type: TripType, currencyCode: String, startDate: Date? = nil, endDate: Date? = nil,
         colorIndex: Int, isArchived: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.typeRaw = type.rawValue
        self.currencyCode = currencyCode
        self.startDate = startDate
        self.endDate = endDate
        self.colorIndex = colorIndex
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var type: TripType {
        get { TripType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    /// People in the order they were added.
    var sortedPeople: [Person] { people.sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) } }

    /// The currency can change only while nothing is recorded in it.
    var currencyIsLocked: Bool { !purchases.isEmpty || !payments.isEmpty }

    /// Every purchase's payers and split in trip currency.
    var costs: [CostShares] { purchases.map(\.costShares) }

    var recordedPayments: [RecordedPayment] {
        payments.compactMap { payment in
            guard let from = payment.from?.id, let to = payment.to?.id else { return nil }
            return RecordedPayment(from: from, to: to, amountMinor: payment.amountMinor)
        }
    }

    /// Balances in the people's display order.
    var balances: [Balance] {
        SettlementService.balances(people: sortedPeople.map(\.id), costs: costs, payments: recordedPayments)
    }

    var plan: [Transfer] {
        SettlementService.plan(people: people.map { PersonRef(id: $0.id, name: $0.name) }, costs: costs,
                               payments: recordedPayments, simplify: simplifyDebts)
    }

    var totalMinor: Int64 { purchases.reduce(0) { $0 + $1.tripAmountMinor } }
    var total: Money { Money(minorUnits: totalMinor, currency: currencyCode) }
    var toSettle: Money { Money(minorUnits: SettlementService.toSettle(balances), currency: currencyCode) }

    func person(_ id: UUID) -> Person? { people.first { $0.id == id } }
}
