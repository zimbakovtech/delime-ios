import Foundation

/// What the fallback reads from a receipt's text when the on-device model isn't available.
public struct ReceiptGuess: Equatable, Sendable {
    public var total: Money?
    public var date: Date?
    /// The total came from a line with a total keyword, not just the largest amount.
    public var totalFromKeyword: Bool

    public init(total: Money?, date: Date?, totalFromKeyword: Bool = false) {
        self.total = total
        self.date = date
        self.totalFromKeyword = totalFromKeyword
    }
}

/// Reads a receipt's OCR text without the model (SPEC §5.6): the total from the line with a total
/// keyword, otherwise the largest amount; the currency from a symbol or code, otherwise the trip
/// currency; the date from common formats.
public enum ReceiptTextParser {
    public static func parse(_ text: String, defaultCurrency: String, timeZone: TimeZone = .current) -> ReceiptGuess {
        let currency = self.currency(in: text) ?? defaultCurrency.uppercased()
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let amounts = lines.map { self.amounts(in: $0, currency: currency) }

        var keywordTotals: [Money] = []
        for (index, line) in lines.enumerated() where isTotalLine(line) {
            if let amount = amounts[index].max(by: { $0.minorUnits < $1.minorUnits }) {
                keywordTotals.append(amount)
            } else if index + 1 < lines.count, let next = amounts[index + 1].max(by: { $0.minorUnits < $1.minorUnits }) {
                keywordTotals.append(next) // "TOTAL" on one line, the amount on the next
            }
        }
        let keyword = keywordTotals.max { $0.minorUnits < $1.minorUnits }
        let total = keyword ?? amounts.joined().max { $0.minorUnits < $1.minorUnits }
        return ReceiptGuess(total: total, date: date(in: text, timeZone: timeZone), totalFromKeyword: keyword != nil)
    }

    /// Every money-looking amount printed on the receipt, in its currency (to check a total read elsewhere).
    public static func printedAmounts(in text: String, defaultCurrency: String) -> Set<Money> {
        let currency = self.currency(in: text) ?? defaultCurrency.uppercased()
        return Set(text.components(separatedBy: .newlines).flatMap { amounts(in: $0, currency: currency) })
    }

    /// Words that mark the total (folded: uppercase, no accents), in Macedonian, English, German,
    /// Greek, Slovak, Czech, Serbo-Croatian and Italian.
    public static let totalKeywords = [
        "TOTAL", "GRAND TOTAL", "AMOUNT DUE", "TOTALE", "ВКУПНО", "ВКУПЕН ИЗНОС", "ИЗНОС", "ЗА НАПЛАТА", "ЗА ПЛАКАЊЕ",
        "SUMME", "ENDSUMME", "GESAMT", "GESAMTBETRAG", "ZU ZAHLEN", "BETRAG", "ΣΥΝΟΛΟ", "ΠΛΗΡΩΤΕΟ", "ΓΕΝΙΚΟ ΣΥΝΟΛΟ",
        "SPOLU", "CELKOM", "CELKEM", "K UHRADE", "NA UHRADU", "UKUPNO", "IZNOS", "ZA NAPLATU", "VKUPNO",
    ]

    /// A line with one of these is never the total even when it names one ("SUMME MWST", "Spolu DPH").
    static let excludedWords = [
        "SUBTOTAL", "SUB TOTAL", "ZWISCHENSUMME", "MEDZISUCET", "MEZISOUCET", "ΥΠΟΣΥΝΟΛΟ", "ΜΕΡΙΚΟ", "MWST", "UST",
        "DPH", "ΦΠΑ", "ДДВ", "PDV", "VAT", "TAX", "NETTO", "ZAKLAD", "BAR", "GEGEBEN", "ZURUCK", "RUCKGELD", "CASH",
        "PLATENO", "HOTOVOST", "VRATENO", "ВРАТЕНО", "ПЛАТЕНО", "ΜΕΤΡΗΤΑ", "ΡΕΣΤΑ", "KARTA", "КАРТИЧКА", "КЕШ",
    ]

    static func folded(_ line: String) -> String {
        let words = line.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).uppercased()
            .split { !$0.isLetter }
        return " " + words.joined(separator: " ") + " "
    }

    static func isTotalLine(_ line: String) -> Bool {
        let text = folded(line)
        guard totalKeywords.contains(where: { text.contains(" \($0) ") }) else { return false }
        return !excludedWords.contains { text.contains(" \($0) ") }
    }

    /// The receipt's currency: the marker that appears most often. Markers that are also words
    /// ("den" in German, "all" and "try" in English, "Ft") count only beside a number.
    public static func currency(in text: String) -> String? {
        let markers: [(pattern: Regex<Substring>, code: String)] = [
            (/€|(?i:\bEUR\b)/, "EUR"),
            (/(?i:ден\.?|\bМКД\b|\bMKD\b|[0-9]\s?den\b|\bden\.?\s?[0-9])/, "MKD"),
            (/\$|(?i:\bUSD\b)/, "USD"),
            (/£|(?i:\bGBP\b)/, "GBP"),
            (/(?i:\bKč\b|\bCZK\b)/, "CZK"),
            (/(?i:\bCHF\b)/, "CHF"),
            (/(?i:\bлв\b|\bBGN\b)/, "BGN"),
            (/(?i:\bдин\b|\bRSD\b)/, "RSD"),
            (/(?i:\bHUF\b|[0-9]\s?Ft\b)/, "HUF"),
            (/(?i:\bzł\b|\bPLN\b)/, "PLN"),
            (/(?i:[0-9]\s?ALL\b|\bALL\s?[0-9]|\bLek[eë]?\b)/, "ALL"),
            (/₺|(?i:[0-9]\s?TRY\b|\bTRY\s?[0-9])/, "TRY"),
        ]
        let counts = markers.map { (code: $0.code, count: text.matches(of: $0.pattern).count) }.filter { $0.count > 0 }
        return counts.max { $0.count < $1.count }?.code
    }

    /// Money-looking numbers on a line: two decimals ("23,40", "1.230,00"), or a whole number right
    /// next to a currency marker ("350 ден"). Dates, times, phone numbers and codes don't qualify.
    static func amounts(in line: String, currency: String) -> [Money] {
        var result: [Money] = []
        for token in matches(of: decimalAmount, in: line).compactMap({ $0.first ?? nil }) {
            let cleaned = token.replacingOccurrences(of: " ", with: "")
            if let money = AmountParser.parse(cleaned, defaultCurrency: currency), money.minorUnits > 0 { result.append(money) }
        }
        if result.isEmpty {
            for token in matches(of: markedAmount, in: line).compactMap({ $0.first ?? nil }) {
                if let money = AmountParser.parse(token, defaultCurrency: currency), money.minorUnits > 0 { result.append(money) }
            }
        }
        // Only amounts in the receipt's currency compete for the total.
        return result.filter { $0.currency == currency }
    }

    /// The first date on the receipt: `dd.MM.yyyy`, `dd/MM/yyyy`, `dd-MM-yyyy`, `dd.MM.yy` or
    /// `yyyy-MM-dd`, with the time beside it when there is one, else 12:00.
    public static func date(in text: String, timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        for groups in matches(of: datePattern, in: text) {
            func number(_ index: Int) -> Int? { groups[index].flatMap { Int($0) } }
            var components = DateComponents()
            if let year = number(4) {
                components.year = year; components.month = number(5); components.day = number(6)
            } else if let year = number(3) {
                components.year = year < 100 ? 2000 + year : year
                components.month = number(2); components.day = number(1)
            }
            components.hour = number(7) ?? 12
            components.minute = number(8) ?? 0
            guard let year = components.year, (2000...2100).contains(year),
                  components.isValidDate(in: calendar), let date = calendar.date(from: components) else { continue }
            return date
        }
        return nil
    }

    // ICU patterns: Swift Regex has no lookbehind.
    private static let decimalAmount = regex(#"(?<![0-9.,])(?:[0-9]{1,3}(?:[.,\u00A0 ][0-9]{3})+|[0-9]+)[.,][0-9]{2}(?![0-9]|[.,][0-9])"#)
    private static let markedAmount = regex(#"(?<![0-9.,])(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)\s?(?:ден\.?|мкд|mkd|den\b|€|eur\b)"#, caseInsensitive: true)
    private static let datePattern = regex(#"(?<![0-9])(?:([0-9]{1,2})[./-]([0-9]{1,2})[./-]([0-9]{4}|[0-9]{2})|([0-9]{4})-([0-9]{2})-([0-9]{2}))(?![0-9])(?:[ T,]+([0-9]{1,2}):([0-9]{2}))?"#)

    private static func regex(_ pattern: String, caseInsensitive: Bool = false) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    /// Each match as [whole match, group 1, group 2, …], nil for groups that didn't take part.
    private static func matches(of regex: NSRegularExpression?, in text: String) -> [[String?]] {
        guard let regex else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
        }
    }
}
