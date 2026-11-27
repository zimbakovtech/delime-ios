import Foundation

extension Money {
    /// Locale-aware currency text: "€84.00", "$3.00", and MKD always as "<number> ден" in whole
    /// denars ("5,166 ден", "5.166 ден"), since the system writes "MKD" in most locales.
    /// Negative amounts use a true minus sign (U+2212).
    public func formatted(locale: Locale = .current) -> String {
        let text: String
        if currency == "MKD" {
            text = numberText(locale: locale) + "\u{00A0}ден"
        } else {
            let style = Decimal.FormatStyle.Currency(code: currency, locale: locale)
                .precision(.fractionLength(CurrencyInfo.digits(for: currency)))
                .rounded(rule: .toNearestOrAwayFromZero)
            text = decimalValue.formatted(style)
        }
        return text.replacingOccurrences(of: "-", with: "\u{2212}")
    }

    /// "2,100.50": the amount without its currency, in the currency's digits.
    public func numberText(locale: Locale = .current) -> String {
        let text = decimalValue.formatted(
            .number.locale(locale)
                .precision(.fractionLength(CurrencyInfo.digits(for: currency)))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
        return text.replacingOccurrences(of: "-", with: "\u{2212}")
    }

    /// Plain decimal text with "." and no grouping, e.g. "1240.50", MKD "1230" (CSV).
    public var plainString: String {
        let digits = CurrencyInfo.digits(for: currency)
        let sign = minorUnits < 0 ? "-" : ""
        let value = minorUnits.magnitude
        guard digits > 0 else { return sign + String(value) }
        var divisor: UInt64 = 1
        for _ in 0..<digits { divisor *= 10 }
        let fraction = String(value % divisor)
        return sign + String(value / divisor) + "." + String(repeating: "0", count: digits - fraction.count) + fraction
    }
}
