import Foundation

public enum BackupError: Error, Equatable, Sendable {
    /// Not JSON, or JSON that isn't a Delime iPhone backup.
    case notDelimeBackup
    /// Made by a newer version of Delime.
    case newerVersion(Int)
    /// A Delime backup whose content is damaged (shape, duplicate ids, broken references, sums).
    case damaged
}

/// The versioned JSON backup (SPEC §5.8): every model plus the settings it carries.
/// Receipt photos are embedded (`imageData`, base64 in JSON) in a manual export, and left out of
/// automatic backups, which keep them in a `Receipts` folder beside the JSON.
public struct BackupDocument: Codable, Sendable, Equatable {
    public static let formatID = "delime-ios-backup"
    public static let currentVersion = 1

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var settings: SettingsRecord
    public var categories: [CategoryRecord]
    public var trips: [TripRecord]

    public init(exportedAt: Date, settings: SettingsRecord, categories: [CategoryRecord], trips: [TripRecord]) {
        self.format = Self.formatID
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.settings = settings
        self.categories = categories
        self.trips = trips
    }

    public struct SettingsRecord: Codable, Sendable, Equatable {
        public var homeCurrency: String
        public var showHomeCurrency: Bool
        /// "1 <code> = x <home>" as decimal strings.
        public var rates: [String: String]
        public var lockMode: String

        public init(homeCurrency: String, showHomeCurrency: Bool, rates: [String: String], lockMode: String) {
            self.homeCurrency = homeCurrency
            self.showHomeCurrency = showHomeCurrency
            self.rates = rates
            self.lockMode = lockMode
        }
    }

    public struct CategoryRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var symbol: String
        public var colorIndex: Int
        public var sortIndex: Int
        public var isArchived: Bool
        public var builtInKey: String?

        public init(id: UUID, name: String, symbol: String, colorIndex: Int, sortIndex: Int, isArchived: Bool, builtInKey: String?) {
            self.id = id
            self.name = name
            self.symbol = symbol
            self.colorIndex = colorIndex
            self.sortIndex = sortIndex
            self.isArchived = isArchived
            self.builtInKey = builtInKey
        }
    }

    public struct TripRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var type: String
        public var currencyCode: String
        public var startDate: Date?
        public var endDate: Date?
        public var colorIndex: Int
        public var isArchived: Bool
        public var simplifyDebts: Bool
        public var createdAt: Date
        public var updatedAt: Date
        public var people: [PersonRecord]
        public var purchases: [PurchaseRecord]
        public var payments: [PaymentRecord]

        public init(id: UUID, name: String, type: String, currencyCode: String, startDate: Date?, endDate: Date?,
                    colorIndex: Int, isArchived: Bool, simplifyDebts: Bool, createdAt: Date, updatedAt: Date,
                    people: [PersonRecord], purchases: [PurchaseRecord], payments: [PaymentRecord]) {
            self.id = id
            self.name = name
            self.type = type
            self.currencyCode = currencyCode
            self.startDate = startDate
            self.endDate = endDate
            self.colorIndex = colorIndex
            self.isArchived = isArchived
            self.simplifyDebts = simplifyDebts
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.people = people
            self.purchases = purchases
            self.payments = payments
        }
    }

    public struct PersonRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var colorIndex: Int
        public var sortIndex: Int

        public init(id: UUID, name: String, colorIndex: Int, sortIndex: Int) {
            self.id = id
            self.name = name
            self.colorIndex = colorIndex
            self.sortIndex = sortIndex
        }
    }

    public struct PurchaseRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var amountMinor: Int64
        public var currencyCode: String
        public var rateToTrip: String?
        public var tripAmountMinor: Int64
        public var date: Date
        public var note: String
        public var splitMode: String
        public var payers: [Portion]
        public var splits: [Portion]
        public var categoryID: UUID?
        public var source: String
        public var createdAt: Date
        public var updatedAt: Date
        public var receipts: [ReceiptRecord]

        public init(id: UUID, name: String, amountMinor: Int64, currencyCode: String, rateToTrip: String?, tripAmountMinor: Int64,
                    date: Date, note: String, splitMode: String, payers: [Portion], splits: [Portion], categoryID: UUID?,
                    source: String, createdAt: Date, updatedAt: Date, receipts: [ReceiptRecord]) {
            self.id = id
            self.name = name
            self.amountMinor = amountMinor
            self.currencyCode = currencyCode
            self.rateToTrip = rateToTrip
            self.tripAmountMinor = tripAmountMinor
            self.date = date
            self.note = note
            self.splitMode = splitMode
            self.payers = payers
            self.splits = splits
            self.categoryID = categoryID
            self.source = source
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.receipts = receipts
        }
    }

    public struct ReceiptRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var fileName: String
        public var createdAt: Date
        /// The JPEG, in a manual export; nil in automatic backups (the photo is in the Receipts folder).
        public var imageData: Data?

        public init(id: UUID, fileName: String, createdAt: Date, imageData: Data? = nil) {
            self.id = id
            self.fileName = fileName
            self.createdAt = createdAt
            self.imageData = imageData
        }
    }

    public struct PaymentRecord: Codable, Sendable, Equatable {
        public var id: UUID
        public var fromID: UUID
        public var toID: UUID
        public var amountMinor: Int64
        public var date: Date
        public var note: String
        public var createdAt: Date

        public init(id: UUID, fromID: UUID, toID: UUID, amountMinor: Int64, date: Date, note: String, createdAt: Date) {
            self.id = id
            self.fromID = fromID
            self.toID = toID
            self.amountMinor = amountMinor
            self.date = date
            self.note = note
            self.createdAt = createdAt
        }
    }

    // MARK: - Coding

    /// Pretty-printed, sorted keys, ISO 8601 UTC dates with nanoseconds so dates round-trip exactly.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            guard date.timeIntervalSinceReferenceDate.isFinite else {
                throw EncodingError.invalidValue(date, .init(codingPath: encoder.codingPath, debugDescription: "Non-finite date"))
            }
            var container = encoder.singleValueContainer()
            try container.encode(Self.string(from: date))
        }
        return try encoder.encode(self)
    }

    /// Reads and validates a whole backup before anything is replaced: the format marker, the
    /// version, the shape, unique ids, every reference, and that every purchase balances.
    public static func decode(_ data: Data) throws -> BackupDocument {
        struct Header: Decodable { let format: String?; let version: Int? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatID,
              let version = header.version else { throw BackupError.notDelimeBackup }
        guard version <= currentVersion else { throw BackupError.newerVersion(version) }
        guard version >= 1 else { throw BackupError.damaged }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try date(from: $0.singleValueContainer().decode(String.self)) }
        guard let document = try? decoder.decode(BackupDocument.self, from: data) else { throw BackupError.damaged }
        guard document.isValid else { throw BackupError.damaged }
        return document
    }

    var isValid: Bool {
        let categoryIDs = Set(categories.map(\.id))
        guard categoryIDs.count == categories.count, CurrencyInfo.isKnown(settings.homeCurrency) else { return false }
        let tripIDs = trips.map(\.id), people = trips.flatMap(\.people), purchases = trips.flatMap(\.purchases)
        let payments = trips.flatMap(\.payments), receipts = purchases.flatMap(\.receipts)
        guard Set(tripIDs).count == tripIDs.count,
              Set(people.map(\.id)).count == people.count,
              Set(purchases.map(\.id)).count == purchases.count,
              Set(payments.map(\.id)).count == payments.count,
              Set(receipts.map(\.id)).count == receipts.count,
              receipts.allSatisfy({ Self.isSafeFileName($0.fileName) })
        else { return false }

        for trip in trips {
            let members = Set(trip.people.map(\.id))
            guard CurrencyInfo.isKnown(trip.currencyCode) else { return false }
            for purchase in trip.purchases {
                let portions = purchase.payers + purchase.splits
                guard purchase.amountMinor > 0, purchase.tripAmountMinor >= 0,
                      CurrencyInfo.isKnown(purchase.currencyCode),
                      SplitMode(rawValue: purchase.splitMode) != nil,
                      !purchase.payers.isEmpty, !purchase.splits.isEmpty,
                      purchase.payers.reduce(0, { $0 + $1.amountMinor }) == purchase.amountMinor,
                      purchase.splits.reduce(0, { $0 + $1.amountMinor }) == purchase.amountMinor,
                      portions.allSatisfy({ members.contains($0.personID) && $0.amountMinor >= 0 }),
                      purchase.categoryID.map(categoryIDs.contains) ?? true
                else { return false }
                if purchase.currencyCode.uppercased() == trip.currencyCode.uppercased() {
                    guard purchase.tripAmountMinor == purchase.amountMinor else { return false }
                } else {
                    guard purchase.rateToTrip.flatMap(CurrencyConverter.rate(from:)) != nil else { return false }
                }
            }
            for payment in trip.payments {
                guard payment.amountMinor > 0, members.contains(payment.fromID), members.contains(payment.toID),
                      payment.fromID != payment.toID else { return false }
            }
        }
        return true
    }

    /// Receipt files are written by name into the app's folder: no paths, no hidden or parent names.
    public static func isSafeFileName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]{0,99}/) != nil && !name.contains("..")
    }

    // Whole seconds via ISO8601FormatStyle plus 9 fraction digits: the style alone keeps only
    // milliseconds and doesn't round-trip them. (From Tally.)
    private static let wholeSeconds = Date.ISO8601FormatStyle()

    private static func string(from date: Date) -> String {
        let seconds = date.timeIntervalSinceReferenceDate
        let whole = seconds.rounded(.down)
        let nanos = min(Int(((seconds - whole) * 1e9).rounded()), 999_999_999)
        let fraction = String(nanos)
        return Date(timeIntervalSinceReferenceDate: whole).formatted(wholeSeconds).dropLast() // drop "Z"
            + "." + String(repeating: "0", count: 9 - fraction.count) + fraction + "Z"
    }

    private static func date(from text: String) throws -> Date {
        guard let dot = text.firstIndex(of: "."), text.hasSuffix("Z"),
              let fraction = Double("0" + text[dot...].dropLast()), fraction < 1
        else { throw BackupError.damaged }
        let whole = try Date(text[..<dot] + "Z", strategy: wholeSeconds)
        return Date(timeIntervalSinceReferenceDate: whole.timeIntervalSinceReferenceDate + fraction)
    }
}
