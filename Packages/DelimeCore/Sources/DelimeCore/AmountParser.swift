import Foundation

/// Reads a typed or scanned amount ("€12,50", "1.234,56 €", "1 234,00 ден", "MKD 1,240.00").
/// Ported from Tally; MKD has 0 digits in Delime, so "1.240,50 ден" rounds to 1241.
public enum AmountParser {
    /// Returns nil when no amount can be read. A bare number is in `defaultCurrency`.
    public static func parse(_ text: String, defaultCurrency: String) -> Money? {
        var text = text.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" }
        if text.first == "(", text.last == ")" { text = String(text.dropFirst().dropLast()) }
        // A marker on either side of the number; a trailing ".–" or ",-" is a zero fraction ("CHF 12.–").
        // A leading "ден." (or "den.", "лв.", "дин.", "din.") keeps its dot, else "ден. 35" reads as .35.
        let pattern = #/(?<pre>[^0-9]*?(?i:(?:ден|den|лв|дин|din)\.)?)(?<number>[0-9.,]*[0-9])(?:[.,][-–—])?(?<post>[^0-9]*)/#
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let pre = match.pre.trimmingCharacters(in: CharacterSet(charactersIn: "-−"))
        let post = String(match.post)
        guard pre.isEmpty || post.isEmpty else { return nil }
        let marker = pre + post
        guard let currency = marker.isEmpty ? defaultCurrency.uppercased() : currency(for: marker) else { return nil }

        var digits = String(match.number)
        var fraction = ""
        if let index = digits.lastIndex(where: { $0 == "." || $0 == "," }) {
            let separator = digits[index]
            let tail = digits[digits.index(after: index)...]
            let bothKinds = digits.contains(".") && digits.contains(",")
            let repeated = digits.filter { $0 == separator }.count > 1
            if bothKinds && repeated { return nil }
            // A lone separator before exactly 3 digits groups thousands, unless the currency has
            // 3 minor digits or nothing but zeros precedes it ("0.500").
            let groupsThousands = tail.count == 3 && CurrencyInfo.digits(for: currency) != 3
                && digits[..<index].contains { $0 != "0" }
            let isDecimal = bothKinds || (!repeated && !groupsThousands)
            if isDecimal {
                fraction = String(tail)
                digits = String(digits[..<index])
            }
            digits.removeAll { $0 == "." || $0 == "," }
        }
        let posix = Locale(identifier: "en_US_POSIX")
        // Zero padding keeps an empty side (".50", no fraction) parseable.
        guard let value = Decimal(string: "0\(digits).\(fraction)0", locale: posix) else { return nil }
        return Money(decimal: value, currency: currency)
    }

    /// The ISO code a currency marker stands for, or nil.
    public static func currency(for marker: String) -> String? {
        switch marker.lowercased() {
        case "ден", "ден.", "den", "den.", "мкд": "MKD"
        case "€": "EUR"
        case "$", "us$": "USD"
        case "£": "GBP"
        case "¥": "JPY"
        case "kč": "CZK"
        case "zł": "PLN"
        case "ft": "HUF"
        case "лв", "лв.": "BGN"
        case "дин", "дин.", "din", "din.": "RSD"
        case "lei": "RON"
        case "₺": "TRY"
        case "₴": "UAH"
        default: CurrencyInfo.isKnown(marker) ? marker.uppercased() : nil
        }
    }
}
