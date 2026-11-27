import Foundation
import Testing
@testable import DelimeCore

@Suite struct CategoryMatcherTests {
    @Test func normalizesScriptsCaseAndDiacritics() {
        #expect(CategoryMatcher.normalize("Кафе") == "kafe")
        #expect(CategoryMatcher.normalize("вечера") == "vecera")
        #expect(CategoryMatcher.normalize("Večera") == "vecera")
        #expect(CategoryMatcher.normalize("VECHERA") == "vecera")
        #expect(CategoryMatcher.normalize("Ноќевање") == CategoryMatcher.normalize("nokjevanje"))
        #expect(CategoryMatcher.normalize("Ѓеврек") == CategoryMatcher.normalize("gjevrek"))
        #expect(CategoryMatcher.normalize("Жито  Лукс!") == "zito luks")
        #expect(CategoryMatcher.normalize("Café crème") == "cafe creme")
        #expect(CategoryMatcher.normalize("Šopska") == CategoryMatcher.normalize("Шопска"))
        #expect(CategoryMatcher.normalize("  ") == "")
    }

    @Test(arguments: [
        ("gorivo", BuiltInCategory.transport), ("Бензин Макпетрол", .transport), ("Gas", .transport), ("Car rental", .transport), ("Rent a car Skopje", .transport),
        ("Kafe Aroma", .drinks), ("кафе", .drinks), ("Pivo", .drinks), ("Coffee", .drinks),
        ("vecera", .food), ("Вечера во Охрид", .food), ("Večera", .food), ("Ice cream", .food), ("Burek", .food),
        ("market", .groceries), ("Маркет", .groceries), ("Vero", .groceries), ("Supermarket Tinex", .groceries),
        ("hotel", .accommodation), ("Apartman Lidija", .accommodation), ("Ноќевање", .accommodation),
        ("Museum tickets", .activities), ("Лежалки", .activities), ("Boat trip", .activities),
        ("Souvenirs", .shopping), ("подарок", .shopping),
    ])
    func wordList(name: String, category: BuiltInCategory) {
        #expect(CategoryMatcher.fromWordList(name) == category)
    }

    @Test func wordListLeavesUnknownNamesAlone() {
        #expect(CategoryMatcher.fromWordList("Xyzzy") == nil)
        #expect(CategoryMatcher.fromWordList("") == nil)
    }

    @Test func wordListHasAboutOneHundredFiftyWords() {
        let terms = CategoryMatcher.wordList.split(separator: "\n").flatMap { $0.split(separator: ":").last?.split(separator: ",") ?? [] }
        #expect(terms.count >= 150)
        #expect(Set(CategoryMatcher.wordIndex.values) == Set(BuiltInCategory.allCases).subtracting([.other]))
    }

    @Test func historyRanksTheMostUsedCategoryInTheLastYear() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        let history: [(name: String, category: String, date: Date)] = [
            ("Kafe", "drinks", now - 10 * day),
            ("кафе", "drinks", now - 20 * day),
            ("KAFE", "food", now - 1 * day),
            ("Kafe", "food", now - 400 * day),   // older than a year
            ("Kafe", "food", now - 401 * day),
            ("Kafe Aroma", "food", now - 2 * day), // another name
        ]
        #expect(CategoryMatcher.fromHistory("Кафе", history: history, active: ["drinks", "food"], now: now) == "drinks")
        #expect(CategoryMatcher.fromHistory("kafe", history: history, active: ["food"], now: now) == "food", "archived categories don't count")
        #expect(CategoryMatcher.fromHistory("Pivo", history: history, active: ["drinks", "food"], now: now) == nil)
        // A tie goes to the most recent.
        let tie: [(name: String, category: String, date: Date)] = [("Taxi", "a", now - 5 * day), ("Taxi", "b", now - 1 * day)]
        #expect(CategoryMatcher.fromHistory("taxi", history: tie, active: ["a", "b"], now: now) == "b")
    }
}

@Suite struct ReceiptTextParserTests {
    /// (fixture, trip currency, total minor, total currency, date "yyyy-MM-dd HH:mm" or nil)
    static let cases: [(String, String, Int64, String, String?)] = [
        ("mk-supermarket", "MKD", 241, "MKD", "2026-09-12 18:42"),
        ("mk-cafe", "EUR", 340, "MKD", "2026-09-14 21:05"),
        ("mk-fuel", "MKD", 3574, "MKD", "2026-09-10 08:15"),
        ("mk-restaurant", "EUR", 1770, "MKD", "2026-09-11 22:31"),
        ("mk-pharmacy", "EUR", 1040, "MKD", "2026-09-13 12:00"),
        ("mk-noinfo", "MKD", 1230, "MKD", nil),
        ("gr-supermarket", "MKD", 990, "EUR", "2026-09-10 11:24"),
        ("gr-taverna", "MKD", 4900, "EUR", "2026-09-11 21:47"),
        ("gr-fuel", "MKD", 7256, "EUR", "2026-09-09 12:20"),
        ("gr-beachbar", "EUR", 3750, "EUR", "2026-09-12 15:03"),
        ("at-billa", "MKD", 757, "EUR", "2026-08-15 09:12"),
        ("at-spar", "EUR", 757, "EUR", "2026-08-16 17:44"),
        ("at-restaurant", "MKD", 6630, "EUR", "2026-08-17 20:15"),
        ("at-fuel", "MKD", 7499, "EUR", "2026-08-18 07:58"),
        ("sk-tesco", "MKD", 518, "EUR", "2026-07-20 10:05"),
        ("sk-restaurant", "MKD", 2760, "EUR", "2026-07-21 13:31"),
        ("sk-billa", "EUR", 437, "EUR", "2026-07-22 18:20"),
    ]

    @Test(arguments: cases)
    func readsTheTotalCurrencyAndDate(name: String, tripCurrency: String, total: Int64, currency: String, date: String?) throws {
        let text = try fixture("receipts/\(name).txt")
        let guess = ReceiptTextParser.parse(text, defaultCurrency: tripCurrency, timeZone: skopje)
        #expect(guess.total == Money(minorUnits: total, currency: currency))
        #expect(guess.date == date.flatMap { DelimeCSV.date($0, timeZone: skopje) })
    }

    @Test func saysWhetherTheTotalHadAKeyword() throws {
        #expect(ReceiptTextParser.parse(try fixture("receipts/gr-taverna.txt"), defaultCurrency: "EUR").totalFromKeyword)
        #expect(!ReceiptTextParser.parse(try fixture("receipts/mk-noinfo.txt"), defaultCurrency: "MKD").totalFromKeyword)
        let printed = ReceiptTextParser.printedAmounts(in: try fixture("receipts/gr-taverna.txt"), defaultCurrency: "MKD")
        #expect(printed.contains(Money(minorUnits: 4900, currency: "EUR")))
        #expect(!printed.contains(Money(minorUnits: 7650, currency: "EUR")))
    }

    @Test func wordsThatLookLikeCurrenciesCountOnlyBesideANumber() throws {
        let spar = try fixture("receipts/at-spar.txt") + "\nDanke fuer den Einkauf"
        #expect(ReceiptTextParser.parse(spar, defaultCurrency: "EUR", timeZone: skopje).total == Money(minorUnits: 757, currency: "EUR"))
        #expect(ReceiptTextParser.currency(in: "Pizza 12,00\nTOTAL 20,00 €\nAll prices include VAT\nThank you all, try again") == "EUR")
        #expect(ReceiptTextParser.currency(in: "Kafe 350 den\nThank you all") == "MKD")
        #expect(ReceiptTextParser.currency(in: "Total 1200 ALL") == "ALL")
    }

    @Test func emptyTextGuessesNothing() {
        #expect(ReceiptTextParser.parse("", defaultCurrency: "EUR") == ReceiptGuess(total: nil, date: nil))
        #expect(ReceiptTextParser.parse("Thank you\nCome again", defaultCurrency: "EUR").total == nil)
    }

    @Test func totalKeywordOnItsOwnLine() {
        let guess = ReceiptTextParser.parse("Pizza 12,00\nWine 18,50\nTOTAL\n30,50\nCash 50,00", defaultCurrency: "EUR")
        #expect(guess.total == Money(minorUnits: 3050, currency: "EUR"))
    }

    @Test func currencyMarkers() {
        #expect(ReceiptTextParser.currency(in: "Total 12,00 €") == "EUR")
        #expect(ReceiptTextParser.currency(in: "ВКУПНО 350 ден.") == "MKD")
        #expect(ReceiptTextParser.currency(in: "Celkem 249,00 Kč") == "CZK")
        #expect(ReceiptTextParser.currency(in: "Thank you") == nil)
    }
}
