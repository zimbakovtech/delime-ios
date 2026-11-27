import DelimeCore
import Foundation
import SwiftData

/// What was bought, who paid and how it's split. Amounts are in the purchase's own currency;
/// `tripAmountMinor` is the total in trip currency at the rate locked when it was saved.
@Model
final class Purchase {
    @Attribute(.unique) var id: UUID
    var name: String
    var amountMinor: Int64
    var currencyCode: String
    /// 1 unit of `currencyCode` in trip currency, as a decimal string; nil for the trip currency.
    var rateToTrip: String?
    var tripAmountMinor: Int64
    var date: Date
    var note: String
    var splitModeRaw: String
    /// `[Portion]` as JSON, in order (DECISIONS #7).
    var payersData: Data
    var splitsData: Data
    var category: Category?
    @Relationship(deleteRule: .cascade, inverse: \Receipt.purchase) var receipts: [Receipt] = []
    var sourceRaw: String
    var createdAt: Date
    var updatedAt: Date
    var trip: Trip?

    init(id: UUID = UUID(), name: String, amount: Money, rateToTrip: String?, tripAmountMinor: Int64, date: Date, note: String,
         splitMode: SplitMode, payers: [Portion], splits: [Portion], category: Category?, source: PurchaseSource, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.amountMinor = amount.minorUnits
        self.currencyCode = amount.currency
        self.rateToTrip = rateToTrip
        self.tripAmountMinor = tripAmountMinor
        self.date = date
        self.note = note
        self.splitModeRaw = splitMode.rawValue
        self.payersData = Self.encode(payers)
        self.splitsData = Self.encode(splits)
        self.category = category
        self.sourceRaw = source.rawValue
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var amount: Money { Money(minorUnits: amountMinor, currency: currencyCode) }
    /// The name, else the category's ("Groceries"), else "Purchase": in the list and in undo toasts.
    var displayName: String {
        name.isEmpty ? (category?.name ?? String(localized: "Purchase")) : name
    }

    var tripAmount: Money { Money(minorUnits: tripAmountMinor, currency: trip?.currencyCode ?? currencyCode) }
    var isConverted: Bool { rateToTrip != nil }

    var splitMode: SplitMode {
        get { SplitMode(rawValue: splitModeRaw) ?? .exact }
        set { splitModeRaw = newValue.rawValue }
    }

    var source: PurchaseSource {
        get { PurchaseSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var payers: [Portion] {
        get { Self.decode(payersData) }
        set { payersData = Self.encode(newValue) }
    }

    var splits: [Portion] {
        get { Self.decode(splitsData) }
        set { splitsData = Self.encode(newValue) }
    }

    /// Payers and split in trip currency (largest remainder; DECISIONS #8).
    var costShares: CostShares { CostShares(payers: payers, splits: splits, tripAmountMinor: tripAmountMinor) }

    /// Everyone who paid or shares it.
    var personIDs: Set<UUID> { Set((payers + splits).map(\.personID)) }

    private static func encode(_ portions: [Portion]) -> Data {
        (try? JSONEncoder().encode(portions)) ?? Data("[]".utf8)
    }

    private static func decode(_ data: Data) -> [Portion] {
        (try? JSONDecoder().decode([Portion].self, from: data)) ?? []
    }
}
