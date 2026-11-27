import Foundation
import Testing
@testable import DelimeCore

private func dec(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

@Suite struct MoneyTests {
    @Test func digitsFollowISOExceptMKD() {
        #expect(CurrencyInfo.digits(for: "EUR") == 2)
        #expect(CurrencyInfo.digits(for: "usd") == 2)
        #expect(CurrencyInfo.digits(for: "JPY") == 0)
        #expect(CurrencyInfo.digits(for: "KWD") == 3)
        #expect(CurrencyInfo.digits(for: "MKD") == 0, "whole denars in Delime")
        #expect(CurrencyInfo.digits(for: "XYZ") == 2)
    }

    @Test func decimalRoundsHalfAwayFromZero() {
        #expect(Money(decimal: dec("12.345"), currency: "EUR") == Money(minorUnits: 1235, currency: "EUR"))
        #expect(Money(decimal: dec("12.344"), currency: "EUR") == Money(minorUnits: 1234, currency: "EUR"))
        #expect(Money(decimal: dec("-0.005"), currency: "EUR") == Money(minorUnits: -1, currency: "EUR"))
        #expect(Money(decimal: dec("1230.5"), currency: "MKD") == Money(minorUnits: 1231, currency: "MKD"))
        #expect(Money(decimal: dec("1.2345"), currency: "KWD") == Money(minorUnits: 1235, currency: "KWD"))
        #expect(Money(decimal: dec("1e30"), currency: "EUR") == nil)
    }

    @Test func plainStringForCSV() {
        #expect(Money(minorUnits: 9000, currency: "EUR").plainString == "90.00")
        #expect(Money(minorUnits: 5, currency: "EUR").plainString == "0.05")
        #expect(Money(minorUnits: 1230, currency: "MKD").plainString == "1230")
        #expect(Money(minorUnits: 1250, currency: "KWD").plainString == "1.250")
        #expect(Money(minorUnits: 1200, currency: "JPY").plainString == "1200")
        #expect(Money(minorUnits: -1275, currency: "EUR").plainString == "-12.75")
    }

    @Test func formatsWithTheLocale() {
        let us = Locale(identifier: "en_US")
        #expect(Money(minorUnits: 8400, currency: "EUR").formatted(locale: us) == "€84.00")
        #expect(Money(minorUnits: 100_000, currency: "EUR").formatted(locale: us) == "€1,000.00")
        #expect(Money(minorUnits: 300, currency: "USD").formatted(locale: us) == "$3.00")
        #expect(Money(minorUnits: 5166, currency: "MKD").formatted(locale: us) == "5,166\u{00A0}ден")
        #expect(Money(minorUnits: 5166, currency: "MKD").formatted(locale: Locale(identifier: "mk_MK")) == "5.166\u{00A0}ден")
        #expect(Money(minorUnits: -850, currency: "EUR").formatted(locale: us) == "\u{2212}€8.50")
        #expect(Money(minorUnits: 1200, currency: "JPY").formatted(locale: us) == "¥1,200")
    }
}

/// (input, defaultCurrency, expected minor units, expected currency). Tally's cases with MKD in whole denars.
private let validCases: [(String, String, Int64, String)] = [
    ("€12,50", "MKD", 1250, "EUR"),
    ("1.234,56 €", "MKD", 123_456, "EUR"),
    ("$3.00", "MKD", 300, "USD"),
    ("12.50 USD", "MKD", 1250, "USD"),
    ("US$ 3", "MKD", 300, "USD"),
    ("£4.20", "MKD", 420, "GBP"),
    ("gbp 4.2", "MKD", 420, "GBP"),
    ("eur 12", "MKD", 1200, "EUR"),
    ("€12", "MKD", 1200, "EUR"),
    ("12€", "MKD", 1200, "EUR"),
    ("$1,000", "MKD", 100_000, "USD"),
    ("1.240 ден", "EUR", 1240, "MKD"),
    ("1.240,00 ден.", "EUR", 1240, "MKD"),
    ("ден 350", "EUR", 350, "MKD"),
    ("MKD 1,240.00", "EUR", 1240, "MKD"),
    ("350 МКД", "EUR", 350, "MKD"),
    ("350 den", "EUR", 350, "MKD"),
    ("350ден", "EUR", 350, "MKD"),
    ("ден. 35", "EUR", 35, "MKD"),
    ("den. 35", "EUR", 35, "MKD"),
    ("лв. 12.50", "EUR", 1250, "BGN"),
    ("ден. 1240", "EUR", 1240, "MKD"),
    ("ден. 12.50", "EUR", 13, "MKD"),
    ("1 234,00 ден", "EUR", 1234, "MKD"),
    ("1.240,50 ден", "EUR", 1241, "MKD"),
    ("350", "MKD", 350, "MKD"),
    ("350", "EUR", 35000, "EUR"),
    ("12.50", "EUR", 1250, "EUR"),
    ("1,5", "EUR", 150, "EUR"),
    ("CHF 12.–", "EUR", 1200, "CHF"),
    ("12,- €", "MKD", 1200, "EUR"),
    ("1.240,– ден", "MKD", 1240, "MKD"),
    ("¥1,200", "MKD", 1200, "JPY"),
    ("jpy 1200", "MKD", 1200, "JPY"),
    ("KWD 1.250", "MKD", 1250, "KWD"),
    ("KWD 1,250.5", "MKD", 1_250_500, "KWD"),
    ("BHD 1.5", "MKD", 1500, "BHD"),
    ("€1\u{00A0}234,56", "MKD", 123_456, "EUR"),
    ("1\u{202F}234,56\u{00A0}€", "MKD", 123_456, "EUR"),
    ("1\u{2009}234,56 €", "MKD", 123_456, "EUR"),
    ("1’234.50 CHF", "MKD", 123_450, "CHF"),
    (" €12.40 ", "MKD", 1240, "EUR"),
    ("-€5.00", "MKD", 500, "EUR"),
    ("\u{2212}€5.00", "MKD", 500, "EUR"),
    ("(€5.00)", "MKD", 500, "EUR"),
    ("€0.99", "MKD", 99, "EUR"),
    ("€.50", "MKD", 50, "EUR"),
    ("€0.500", "MKD", 50, "EUR"),
    ("12,5 €", "MKD", 1250, "EUR"),
    ("1,234 USD", "MKD", 123_400, "USD"),
    ("1.234.567,89 €", "MKD", 123_456_789, "EUR"),
    ("1,234,567.89 USD", "MKD", 123_456_789, "USD"),
    ("1.234.567 ден", "EUR", 1_234_567, "MKD"),
    ("12.3456 €", "MKD", 1235, "EUR"),
    ("¥12.5", "MKD", 13, "JPY"),
    // Receipt formats
    ("23,40 EUR", "MKD", 2340, "EUR"),
    ("EUR 23,40", "MKD", 2340, "EUR"),
    ("23.40€", "MKD", 2340, "EUR"),
    ("1.230,00", "MKD", 1230, "MKD"),
    ("1.230,00", "EUR", 123_000, "EUR"),
    ("Kč 249,00", "EUR", 24900, "CZK"),
]

@Suite struct AmountParserTests {
    @Test(arguments: validCases)
    func parses(input: String, defaultCurrency: String, minorUnits: Int64, currency: String) {
        #expect(AmountParser.parse(input, defaultCurrency: defaultCurrency) == Money(minorUnits: minorUnits, currency: currency))
    }

    @Test(arguments: [
        "", "   ", "abc", "€", "12 € $", "€12 $", "€12 EUR", "ABC 12", "12abc", "1a2",
        "1.2.3,4,5", "1,234.567,89", "()", "-", "12-",
    ])
    func rejects(input: String) {
        #expect(AmountParser.parse(input, defaultCurrency: "EUR") == nil)
    }
}

@Suite struct CurrencyConverterTests {
    @Test(arguments: [
        (Int64(1000), "EUR", "61.5", "MKD", Int64(615)),  // EUR 10.00 → 615 ден
        (1, "EUR", "61.5", "MKD", 1),                      // 0.615 rounds away from zero
        (1230, "MKD", "0.01626", "EUR", 2000),             // the brief's Kafe: 19.9998 → 20.00
        (300, "USD", "56.123", "MKD", 168),                // 168.369
        (1200, "JPY", "0.0061", "EUR", 732),               // 0 digits in
        (100, "MKD", "0.0054", "KWD", 540),                // 3 digits out: 0.540 KWD
        (1000, "EUR", "0.33", "KWD", 3300),
    ])
    func convert(minor: Int64, currency: String, rate: String, target: String, expected: Int64) {
        let result = CurrencyConverter.convert(Money(minorUnits: minor, currency: currency), rate: dec(rate), to: target)
        #expect(result == Money(minorUnits: expected, currency: target))
    }

    @Test func rejectsBadRateAndOverflow() {
        let eur = Money(minorUnits: 1000, currency: "EUR")
        #expect(CurrencyConverter.convert(eur, rate: 0, to: "MKD") == nil)
        #expect(CurrencyConverter.convert(eur, rate: -1, to: "MKD") == nil)
        #expect(CurrencyConverter.convert(Money(minorUnits: .max, currency: "EUR"), rate: 2, to: "USD") == nil)
    }

    @Test(arguments: [("61.5", "61.5"), ("61,5", "61.5"), (" 61.50 ", "61.5"), ("1 234,5", "1234.5"), ("0.01626", "0.01626")])
    func parseRate(text: String, expected: String) {
        #expect(CurrencyConverter.parseRate(text) == dec(expected))
    }

    @Test(arguments: ["abc", "0", "-1", "", ".", "61.5abc", "1.2.3"])
    func parseRateRejects(text: String) {
        #expect(CurrencyConverter.parseRate(text) == nil)
    }

    @Test func crossRatesFromTypedRates() {
        let table = RateTable(home: "MKD", rates: ["EUR": dec("61.5"), "USD": dec("57")])
        #expect(table.rate(from: "EUR", to: "MKD") == dec("61.5"))
        #expect(table.rate(from: "MKD", to: "EUR") == dec("0.01626016260"))
        #expect(table.rate(from: "USD", to: "EUR") == dec("0.9268292683"))
        #expect(table.rate(from: "EUR", to: "EUR") == 1)
        #expect(table.rate(from: "GBP", to: "EUR") == nil)
        // 1230 ден at the derived rate is exactly €20.00.
        let rate = table.rate(from: "MKD", to: "EUR")!
        #expect(CurrencyConverter.convert(Money(minorUnits: 1230, currency: "MKD"), rate: rate, to: "EUR")?.minorUnits == 2000)
        #expect(table.inHome(Money(minorUnits: 8400, currency: "EUR")) == Money(minorUnits: 5166, currency: "MKD"))
    }
}
