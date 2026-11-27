import Foundation

/// An amount in a currency's minor units. The only money type in Delime.
/// MKD has 0 minor digits in Delime (whole denars); see `CurrencyInfo.digits(for:)`.
public struct Money: Hashable, Sendable, Codable {
    public var minorUnits: Int64
    /// ISO 4217 code, uppercased.
    public var currency: String

    public init(minorUnits: Int64, currency: String) {
        self.minorUnits = minorUnits
        self.currency = currency.uppercased()
    }

    public static func zero(_ currency: String) -> Money {
        Money(minorUnits: 0, currency: currency)
    }

    /// Rounds `decimal` half away from zero to the currency's minor digits.
    /// Returns nil when the value doesn't fit in `Int64` minor units.
    public init?(decimal: Decimal, currency: String) {
        let code = currency.uppercased()
        let scaled = decimal * CurrencyInfo.scale(for: code)
        guard let minor = scaled.roundedInt64() else { return nil }
        self.init(minorUnits: minor, currency: code)
    }

    /// The amount in major units, e.g. 1250 EUR minor → 12.5.
    public var decimalValue: Decimal {
        Decimal(minorUnits) / CurrencyInfo.scale(for: currency)
    }

    public var isZero: Bool { minorUnits == 0 }

    public static func + (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "Never add different currencies")
        return Money(minorUnits: lhs.minorUnits + rhs.minorUnits, currency: lhs.currency)
    }

    public static func - (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "Never subtract different currencies")
        return Money(minorUnits: lhs.minorUnits - rhs.minorUnits, currency: lhs.currency)
    }

    public static prefix func - (value: Money) -> Money {
        Money(minorUnits: -value.minorUnits, currency: value.currency)
    }
}

public enum CurrencyInfo {
    /// The default home currency.
    public static let defaultHome = "MKD"
    /// Default MKD per 1 EUR, prefilled while home is MKD.
    public static let defaultEURRate = Decimal(string: "61.5", locale: Locale(identifier: "en_US_POSIX")) ?? 61

    /// Minor-unit digits: ISO 4217, except MKD, which Delime keeps in whole denars
    /// (deni aren't used in practice). Unknown codes default to 2.
    public static func digits(for code: String) -> Int {
        switch code.uppercased() {
        case "MKD":
            0
        case "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG", "RWF",
             "UGX", "UYI", "VND", "VUV", "XAF", "XOF", "XPF":
            0
        case "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND":
            3
        case "CLF", "UYW":
            4
        default:
            2
        }
    }

    /// 10^digits as a Decimal.
    public static func scale(for code: String) -> Decimal {
        var result = Decimal(1)
        for _ in 0..<digits(for: code) { result *= 10 }
        return result
    }

    /// True for codes the system knows as ISO currencies.
    public static func isKnown(_ code: String) -> Bool {
        let upper = code.uppercased()
        guard upper.count == 3 else { return false }
        return Locale.Currency.isoCurrencies.contains { $0.identifier == upper }
    }

    /// Every ISO currency the system knows, uppercased and sorted.
    public static var allCodes: [String] {
        Locale.Currency.isoCurrencies.map { $0.identifier.uppercased() }
            .filter { $0.count == 3 && $0.allSatisfy(\.isLetter) }
            .sorted()
    }
}

extension Decimal {
    /// Rounds half away from zero to an integer and converts to `Int64`, or nil on overflow.
    func roundedInt64() -> Int64? {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain) // .plain = half away from zero
        guard rounded.isFinite,
              rounded <= Decimal(Int64.max), rounded >= Decimal(Int64.min) else { return nil }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    /// Rounds half away from zero to `scale` fraction digits.
    func rounded(scale: Int) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }

    /// Rounds half away from zero to `digits` significant digits (positive values).
    public func rounded(significantDigits digits: Int) -> Decimal {
        guard self > 0 else { return self }
        var magnitude = 0 // 10^magnitude <= self < 10^(magnitude+1)
        var probe = self
        while probe >= 10 { probe /= 10; magnitude += 1 }
        while probe < 1 { probe *= 10; magnitude -= 1 }
        return rounded(scale: digits - 1 - magnitude)
    }
}
