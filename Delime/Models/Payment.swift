import DelimeCore
import Foundation
import SwiftData

/// A recorded settle-up payment ("Mark as paid"), in trip currency.
@Model
final class Payment {
    @Attribute(.unique) var id: UUID
    var from: Person?
    var to: Person?
    var amountMinor: Int64
    var date: Date
    var note: String
    var createdAt: Date
    var trip: Trip?

    init(id: UUID = UUID(), from: Person, to: Person, amountMinor: Int64, date: Date, note: String, createdAt: Date = .now) {
        self.id = id
        self.from = from
        self.to = to
        self.amountMinor = amountMinor
        self.date = date
        self.note = note
        self.createdAt = createdAt
    }

    var amount: Money { Money(minorUnits: amountMinor, currency: trip?.currencyCode ?? "EUR") }
}
