import Foundation

public enum CurrencyConverter {
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// `rate` = units of `target` per 1 unit of `money.currency`. Rounds half away from zero
    /// to the target's minor digits. nil if rate <= 0 or on overflow.
    public static func convert(_ money: Money, rate: Decimal, to target: String) -> Money? {
        guard rate > 0 else { return nil }
        return Money(decimal: money.decimalValue * rate, currency: target)
    }

    /// Accepts "61.5", "61,5", " 61.50 ", "1 234,5". nil for non-numbers, zero or negative.
    public static func parseRate(_ text: String) -> Decimal? {
        let cleaned = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        // Decimal(string:) accepts a numeric prefix ("61.5abc"), so validate the whole string first.
        guard cleaned.wholeMatch(of: /[0-9]*\.?[0-9]*/) != nil,
              let value = Decimal(string: cleaned, locale: posix), value > 0 else { return nil }
        return value
    }

    /// Canonical POSIX text without trailing zeros: 61.5 → "61.5", 62 → "62".
    public static func rateString(_ rate: Decimal) -> String {
        rate.description
    }

    /// A stored canonical rate string.
    public static func rate(from stored: String) -> Decimal? {
        parseRate(stored)
    }
}

/// The owner's typed rates: "1 <code> = x <home>". The home currency's own rate is 1.
public struct RateTable: Sendable, Equatable {
    public var home: String
    public var rates: [String: Decimal]

    public init(home: String, rates: [String: Decimal]) {
        self.home = home.uppercased()
        self.rates = rates
    }

    /// Home units per 1 unit of `code`; nil when no rate was typed.
    public func homeRate(of code: String) -> Decimal? {
        let code = code.uppercased()
        if code == home { return 1 }
        return rates[code].flatMap { $0 > 0 ? $0 : nil }
    }

    /// Units of `target` per 1 unit of `source`, from the typed rates, rounded to 10 significant
    /// digits (the value a purchase locks); 1 for the same currency; nil when a rate is missing.
    public func rate(from source: String, to target: String) -> Decimal? {
        if source.uppercased() == target.uppercased() { return 1 }
        guard let sourceRate = homeRate(of: source), let targetRate = homeRate(of: target) else { return nil }
        return (sourceRate / targetRate).rounded(significantDigits: 10)
    }

    /// `money` in home currency at today's rate, or nil without a rate.
    public func inHome(_ money: Money) -> Money? {
        guard let rate = homeRate(of: money.currency) else { return nil }
        return CurrencyConverter.convert(money, rate: rate, to: home)
    }
}
