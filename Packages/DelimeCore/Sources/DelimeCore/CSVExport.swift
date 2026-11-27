import Foundation

/// One trip as export writes it.
public struct ExportTrip: Sendable {
    public var name: String
    public var type: TripType
    public var start: Date?
    public var end: Date?
    public var currencyCode: String
    public var isArchived: Bool
    /// In display order.
    public var people: [String]
    /// Purchases and payments in the order to write them (oldest first).
    public var entries: [ResolvedEntry]

    public init(name: String, type: TripType, start: Date?, end: Date?, currencyCode: String, isArchived: Bool,
                people: [String], entries: [ResolvedEntry]) {
        self.name = name
        self.type = type
        self.start = start
        self.end = end
        self.currencyCode = currencyCode
        self.isArchived = isArchived
        self.people = people
        self.entries = entries
    }
}

extension DelimeCSV {
    /// Writes Delime CSV v1: per trip a `trip` row, its `person` rows, then its purchases and
    /// settlements. RFC 4180 with CRLF. `rate` only when a row's currency differs from the trip's.
    public static func write(_ trips: [ExportTrip], timeZone: TimeZone = .current) -> String {
        let minutes = formatter("yyyy-MM-dd HH:mm", timeZone: timeZone)
        var lines = [columns]
        for trip in trips {
            func row(_ values: [String: String]) {
                lines.append(columns.map { values[$0] ?? "" })
            }
            row([
                "trip": trip.name, "trip_type": trip.type.rawValue,
                "trip_start": trip.start.map { dayText($0, timeZone: timeZone) } ?? "",
                "trip_end": trip.end.map { dayText($0, timeZone: timeZone) } ?? "",
                "trip_currency": trip.currencyCode, "trip_status": trip.isArchived ? "archived" : "active", "kind": "trip",
            ])
            for person in trip.people { row(["trip": trip.name, "kind": "person", "name": person]) }
            for entry in trip.entries {
                switch entry {
                case .purchase(let p):
                    func list(_ items: [NamedAmount]) -> String {
                        items.map { "\($0.name)=\(Money(minorUnits: $0.amountMinor, currency: p.amount.currency).plainString)" }
                            .joined(separator: "; ")
                    }
                    row([
                        "trip": trip.name, "kind": "purchase", "date": minutes.string(from: p.date),
                        "name": p.name, "category": p.category, "amount": p.amount.plainString, "currency": p.amount.currency,
                        "rate": rateText(p.rate, p.amount.currency, trip.currencyCode),
                        "paid_by": list(p.payers), "split": list(p.splits), "note": p.note,
                    ])
                case .payment(let p):
                    row([
                        "trip": trip.name, "kind": "settlement", "date": minutes.string(from: p.date),
                        "amount": p.amount.plainString, "currency": p.amount.currency,
                        "rate": rateText(p.rate, p.amount.currency, trip.currencyCode),
                        "paid_by": p.from, "split": p.to, "note": p.note,
                    ])
                }
            }
        }
        return lines.map { $0.map { CSVReader.escape($0) }.joined(separator: ",") + "\r\n" }.joined()
    }

    private static func rateText(_ rate: Decimal?, _ currency: String, _ tripCurrency: String) -> String {
        guard currency.uppercased() != tripCurrency.uppercased(), let rate else { return "" }
        return CurrencyConverter.rateString(rate)
    }

    /// "Delime 2026-11-27.csv" (all trips) or "Delime – Thassos, Greece.csv" (one trip).
    public static func fileName(trip: String? = nil, date: Date = .now, timeZone: TimeZone = .current) -> String {
        guard let trip else { return "Delime \(dayText(date, timeZone: timeZone)).csv" }
        let safe = trip.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return "Delime – \(safe).csv"
    }
}
