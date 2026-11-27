import Foundation

/// RFC 4180 fields: quotes, `""` escapes, delimiters and line breaks inside quotes, CRLF or LF,
/// a leading byte order mark. Blank lines are skipped. (From Tally.)
public enum CSVReader {
    public static func rows(_ text: String, delimiter: Unicode.Scalar = ",") -> [[String]] {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false

        func endField() {
            row.append(String(field))
            field = String.UnicodeScalarView()
        }
        func endRow() {
            endField()
            if !row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
            row = []
        }

        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if inQuotes {
                if scalar == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(scalar)
                }
            } else if scalar == "\"", field.allSatisfy({ $0 == " " }) {
                // Only at a field's start: a stray inch mark ("Pizza 12\"") stays text.
                inQuotes = true
            } else if scalar == delimiter {
                endField()
            } else if scalar == "\r" || scalar == "\n" {
                if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" { index += 1 }
                endRow()
            } else {
                field.append(scalar)
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }

    /// Comma or semicolon, from the header line: semicolon when it has more semicolons than commas.
    public static func delimiter(forHeader text: String) -> Unicode.Scalar {
        let header = text.prefix { $0 != "\n" && $0 != "\r" }
        return header.filter { $0 == ";" }.count > header.filter { $0 == "," }.count ? ";" : ","
    }

    /// Quotes a field containing the delimiter, a quote, CR or LF; doubles inner quotes.
    public static func escape(_ field: String, delimiter: Character = ",") -> String {
        let special = "\"\r\n" + String(delimiter)
        // Scalars, not Characters: "\r\n" is one Character and wouldn't match.
        guard field.unicodeScalars.contains(where: { special.unicodeScalars.contains($0) }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
    }
}

/// One data row of a Delime CSV file (KICKOFF §3.3), every cell as written (trimmed), so a row that
/// can't be read can be shown and fixed by hand.
public struct CSVLine: Hashable, Sendable, Identifiable {
    /// 1-based position among the data rows.
    public let id: Int
    public var trip: String
    public var tripType = ""
    public var tripStart = ""
    public var tripEnd = ""
    public var tripCurrency = ""
    public var tripStatus = ""
    public var kind: String
    public var date = ""
    public var name = ""
    public var category = ""
    public var amount = ""
    public var currency = ""
    public var rate = ""
    public var paidBy = ""
    public var split = ""
    public var note = ""

    public init(id: Int, trip: String, kind: String) {
        self.id = id
        self.trip = trip
        self.kind = kind
    }

    public var tripKey: String { DelimeCSV.key(trip) }
    public var normalizedKind: String { kind.trimmingCharacters(in: .whitespaces).lowercased() }
}

public enum CSVError: Error, Equatable, Sendable {
    case empty
    /// Required columns the header doesn't name.
    case missingColumns([String])
}

/// The Delime CSV format, version 1 (KICKOFF §3.3): read and write.
public enum DelimeCSV {
    public static let columns = [
        "trip", "trip_type", "trip_start", "trip_end", "trip_currency", "trip_status",
        "kind", "date", "name", "category", "amount", "currency", "rate", "paid_by", "split", "note",
    ]
    public static let requiredColumns = ["trip", "kind"]

    /// Trip names match trimmed and ignoring case.
    public static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func parse(_ text: String) throws -> [CSVLine] {
        let rows = CSVReader.rows(text, delimiter: CSVReader.delimiter(forHeader: text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text))
        guard let header = rows.first else { throw CSVError.empty }
        var columns: [String: Int] = [:]
        for (index, name) in header.enumerated() {
            let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if columns[key] == nil { columns[key] = index }
        }
        let missing = requiredColumns.filter { columns[$0] == nil }
        guard missing.isEmpty else { throw CSVError.missingColumns(missing) }
        guard rows.count > 1 else { throw CSVError.empty }

        return rows.dropFirst().enumerated().map { offset, cells in
            func cell(_ name: String) -> String {
                guard let index = columns[name], index < cells.count else { return "" }
                return cells[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var line = CSVLine(id: offset + 1, trip: cell("trip"), kind: cell("kind"))
            line.tripType = cell("trip_type")
            line.tripStart = cell("trip_start")
            line.tripEnd = cell("trip_end")
            line.tripCurrency = cell("trip_currency")
            line.tripStatus = cell("trip_status")
            line.date = cell("date")
            line.name = cell("name")
            line.category = cell("category")
            line.amount = cell("amount")
            line.currency = cell("currency")
            line.rate = cell("rate")
            line.paidBy = cell("paid_by")
            line.split = cell("split")
            line.note = cell("note")
            return line
        }
    }

    // MARK: - Values

    /// A plain positive amount with "." for decimals and no grouping, in `currency`'s digits.
    public static func amount(_ text: String, currency: String) -> AmountReading {
        guard text.wholeMatch(of: /[0-9]+(\.[0-9]+)?/) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return .unreadable }
        let fractionDigits = text.split(separator: ".").dropFirst().first?.count ?? 0
        guard fractionDigits <= CurrencyInfo.digits(for: currency) else { return .tooManyDigits }
        guard let money = Money(decimal: value, currency: currency) else { return .unreadable }
        return .money(money)
    }

    public enum AmountReading: Equatable, Sendable {
        case money(Money)
        case unreadable
        /// More fraction digits than the currency has (an MKD amount with deni).
        case tooManyDigits
    }

    /// `YYYY-MM-DD HH:mm` local, `YYYY-MM-DD` (taken as 12:00 local) or ISO 8601 with an offset.
    public static func date(_ text: String, timeZone: TimeZone) -> Date? {
        // The forms Delime writes, without a DateFormatter (slow to make, and a file has thousands of rows).
        if let match = text.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})(?: ([0-9]{2}):([0-9]{2}))?/) {
            return date(year: match.1, month: match.2, day: match.3, hour: match.4 ?? "12", minute: match.5 ?? "00", timeZone: timeZone)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.isLenient = false
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mmXXXXX",
                       "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    /// `YYYY-MM-DD` at 12:00 local, away from any day boundary.
    public static func day(_ text: String, timeZone: TimeZone) -> Date? {
        guard let match = text.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/) else { return nil }
        return date(year: match.1, month: match.2, day: match.3, hour: "12", minute: "00", timeZone: timeZone)
    }

    private static func date(year: Substring, month: Substring, day: Substring, hour: Substring, minute: Substring,
                             timeZone: TimeZone) -> Date? {
        guard let year = Int(year), let month = Int(month), let day = Int(day), let hour = Int(hour), let minute = Int(minute)
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard components.isValidDate(in: calendar), let date = calendar.date(from: components) else { return nil }
        return date
    }

    static func dayText(_ date: Date, timeZone: TimeZone) -> String {
        formatter("yyyy-MM-dd", timeZone: timeZone).string(from: date)
    }

    /// Made once per file written, not per row.
    static func formatter(_ pattern: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter
    }
}
