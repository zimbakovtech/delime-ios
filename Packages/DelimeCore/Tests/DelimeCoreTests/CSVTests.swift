import Foundation
import Testing
@testable import DelimeCore

let skopje = TimeZone(identifier: "Europe/Skopje")!
let mkdRates = RateTable(home: "MKD", rates: ["EUR": Decimal(string: "61.5")!])

func fixture(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8)
}

func plan(_ text: String, existing: [ExistingTrip] = [], rates: RateTable = mkdRates) throws -> ImportPlan {
    ImportPlanner.plan(try DelimeCSV.parse(text), existing: existing, rates: rates, defaultCurrency: "EUR", timeZone: skopje)
}

/// A one-trip file: the header, a trip row, then `rows` (kind and onwards, comma-separated).
func file(_ rows: [String], trip: String = "Trip", currency: String = "EUR") -> String {
    let header = "trip,trip_type,trip_start,trip_end,trip_currency,trip_status,kind,date,name,category,amount,currency,rate,paid_by,split,note"
    return ([header, "\(trip),,,,\(currency),,trip,,,,,,,,,"] + rows.map { "\(trip),,,,,,\($0)" }).joined(separator: "\n")
}

private func balance(_ trip: PlannedTrip, _ preview: TripPreview, _ name: String) -> Balance? {
    guard let person = trip.person(named: name) else { return nil }
    return preview.balances.first { $0.personID == person.id }
}

@Suite struct CSVReaderTests {
    @Test func quotingDelimitersAndNewlines() {
        let rows = CSVReader.rows("a,\"b, c\",\"say \"\"hi\"\"\"\r\n\"line\nbreak\",x,\n\n,,\n")
        #expect(rows == [["a", "b, c", "say \"hi\""], ["line\nbreak", "x", ""]])
    }

    @Test func semicolonsAndBOM() throws {
        let text = "\u{FEFF}Trip;KIND;Date;Name;Amount;Currency;Paid_By;Split;Extra\nBeach;purchase;2026-09-09 12:20;\"Ice; cream\";6.00;EUR;Ana;Ana; x\n"
        let lines = try DelimeCSV.parse(text)
        #expect(lines.count == 1)
        #expect(lines[0].trip == "Beach")
        #expect(lines[0].name == "Ice; cream")
        #expect(lines[0].kind == "purchase")
        #expect(lines[0].split == "Ana")
    }

    @Test func escapesOnlyWhenNeeded() {
        #expect(CSVReader.escape("plain") == "plain")
        #expect(CSVReader.escape("Thassos, Greece") == "\"Thassos, Greece\"")
        #expect(CSVReader.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSVReader.escape("two\nlines") == "\"two\nlines\"")
    }

    @Test func errors() {
        #expect(throws: CSVError.empty) { try DelimeCSV.parse("") }
        #expect(throws: CSVError.empty) { try DelimeCSV.parse("trip,kind\n") }
        #expect(throws: CSVError.missingColumns(["trip"])) { try DelimeCSV.parse("date,kind,amount\n2026-01-01,purchase,1\n") }
    }
}

@Suite struct CSVImportTests {
    @Test func readsTheBriefsExample() throws {
        let result = try plan(fixture("thassos.csv"))
        #expect(result.trips.count == 1)
        let trip = result.trips[0]
        #expect(trip.name == "Thassos, Greece")
        #expect(trip.existing == nil)
        #expect(trip.type == .vacation)
        #expect(trip.currencyCode == "EUR")
        #expect(trip.people.map(\.name) == ["Ana", "Marko", "Eva", "Ivan"])
        #expect(trip.entries.count == 4)
        #expect(trip.entries.allSatisfy { $0.fix == nil && !$0.isDuplicate })

        guard case .purchase(let kafe)? = trip.entries[2].entry else { Issue.record("Kafe isn't a purchase"); return }
        #expect(kafe.amount == Money(minorUnits: 1230, currency: "MKD"))
        #expect(kafe.rate == Decimal(string: "0.01626"))
        #expect(kafe.tripAmountMinor == 2000)
        #expect(kafe.splitMode == .equal)
        guard case .purchase(let dinner)? = trip.entries[1].entry else { return }
        #expect(dinner.splits.map(\.amountMinor) == [1525, 1525, 1525, 1525])
        #expect(dinner.payers == [NamedAmount(name: "Eva", amountMinor: 4000), NamedAmount(name: "Ivan", amountMinor: 2100)])

        let preview = trip.preview(including: result.defaultIncluded)
        #expect(preview.purchases == 3)
        #expect(preview.payments == 1)
        #expect(preview.totalMinor == 17100)
        let ana = balance(trip, preview, "Ana")
        #expect(ana?.paid == 2000)
        #expect(ana?.share == 4775)
        #expect(ana?.net == -2775)
        #expect(balance(trip, preview, "Marko")?.net == 998)
        #expect(balance(trip, preview, "Eva")?.net == 3452)
        #expect(balance(trip, preview, "Ivan")?.net == -1675)
        #expect(preview.balances.reduce(0) { $0 + $1.net } == 0)
    }

    @Test func allThreeDateForms() {
        let local = DelimeCSV.date("2026-09-09 12:20", timeZone: skopje)
        #expect(local == ISO8601DateFormatter().date(from: "2026-09-09T10:20:00Z"))
        #expect(DelimeCSV.date("2026-09-09", timeZone: skopje) == ISO8601DateFormatter().date(from: "2026-09-09T10:00:00Z"), "a day is 12:00 local")
        #expect(DelimeCSV.date("2026-09-09T12:20:00+02:00", timeZone: skopje) == local)
        #expect(DelimeCSV.date("2026-09-09T10:20Z", timeZone: skopje) == local)
        for bad in ["2026-13-01", "09.09.2026", "2026-02-30", "yesterday", "", "2026-09-09 25:00"] {
            #expect(DelimeCSV.date(bad, timeZone: skopje) == nil, "\(bad)")
        }
    }

    @Test func equalSplitShorthandAndPayers() throws {
        let result = try plan(file([
            "purchase,2026-09-10 21:05,Taxi,,10.00,EUR,,Ana,Ana; Marko; Eva,",
            "purchase,2026-09-10 21:06,Wine,,10.00,EUR,,Ana; Marko,Ana=5.00; Marko=3.00; Eva=2.00,",
        ]))
        guard case .purchase(let taxi)? = result.trips[0].entries[0].entry,
              case .purchase(let wine)? = result.trips[0].entries[1].entry else { Issue.record("not purchases"); return }
        #expect(taxi.splits.map(\.amountMinor) == [334, 333, 333])
        #expect(taxi.payers == [NamedAmount(name: "Ana", amountMinor: 1000)])
        #expect(taxi.splitMode == .equal)
        #expect(taxi.category == "Other", "empty category means Other")
        #expect(wine.payers.map(\.amountMinor) == [500, 500], "several names without amounts share equally")
        #expect(wine.splitMode == .exact)
    }

    @Test func everyNeedsAFixReason() throws {
        let rows = [
            "dinner,2026-09-10 21:05,X,,10.00,EUR,,Ana,Ana,",            // unknown kind
            "purchase,10/09/2026,X,,10.00,EUR,,Ana,Ana,",                  // date
            "purchase,2026-09-10,X,,10.00,EURO,,Ana,Ana,",                 // currency
            "purchase,2026-09-10,X,,\"1,234.00\",EUR,,Ana,Ana,",           // grouping isn't allowed
            "purchase,2026-09-10,X,,0,EUR,,Ana,Ana,",                       // amount not above zero
            "purchase,2026-09-10,X,,12.5.0,EUR,,Ana,Ana,",                  // amount
            "purchase,2026-09-10,X,,1230.50,MKD,0.01626,Ana,Ana,",          // MKD with deni
            "purchase,2026-09-10,X,,10.00,USD,,Ana,Ana,",                   // no rate for USD
            "purchase,2026-09-10,X,,10.00,USD,abc,Ana,Ana,",                // unreadable rate
            "purchase,2026-09-10,X,,10.00,EUR,,Ana=6.00; Marko=3.00,Ana,",  // payers short by 1.00
            "purchase,2026-09-10,X,,10.00,EUR,,Ana,Ana=6.00; Marko=5.00,",  // split over by 1.00
            "purchase,2026-09-10,X,,10.00,EUR,,Ana=x,Ana,",                 // unreadable payers
            "purchase,2026-09-10,X,,10.00,EUR,,Ana,Ana=5.00; Marko,",       // mixed forms
            "purchase,2026-09-10,X,,10.00,EUR,,,Ana,",                      // no payer
            "settlement,2026-09-10,,,10.00,EUR,,Ana; Marko,Eva,",           // two payers
            "settlement,2026-09-10,,,10.00,EUR,,Ana,Ana,",                  // same person
            "settlement,2026-09-10,,,10.00,EUR,,Ana=4.00,Eva,",             // partial amount on the payer
        ]
        let entries = try plan(file(rows)).trips[0].entries
        let reasons = entries.map(\.fix)
        let eur = { (minor: Int64) in Money(minorUnits: minor, currency: "EUR") }
        #expect(reasons == [
            .unknownKind("dinner"), .unreadableDate, .unreadableCurrency, .unreadableAmount, .unreadableAmount,
            .unreadableAmount, .tooManyDigits(currency: "MKD"), .missingRate(currency: "USD"), .unreadableRate,
            .payersDontAddUp(difference: eur(-100)), .splitDoesntAddUp(difference: eur(100)), .unreadablePayers,
            .unreadableSplit, .unreadablePayers, .settlementPeople, .settlementPeople, .settlementPeople,
        ])
        #expect(try plan(file(["purchase,2026-09-10,X,,10.00,EUR,,Ana,Ana,"]).replacingOccurrences(of: "\nTrip,,,,,,purchase", with: "\n,,,,,,purchase")).entries.last?.fix == .missingTrip)
    }

    @Test func typedRatesFillAnEmptyRate() throws {
        let rates = RateTable(home: "MKD", rates: ["EUR": Decimal(string: "61.5")!, "USD": Decimal(string: "57")!])
        let entries = try plan(file(["purchase,2026-09-10,X,,10.00,USD,,Ana,Ana,", "purchase,2026-09-10,Y,,615,MKD,,Ana,Ana,"]), rates: rates).trips[0].entries
        guard case .purchase(let usd)? = entries[0].entry, case .purchase(let mkd)? = entries[1].entry else { Issue.record("unreadable"); return }
        #expect(usd.rate == Decimal(string: "0.9268292683"))
        #expect(usd.tripAmountMinor == 927)
        #expect(mkd.tripAmountMinor == 1000)
    }

    @Test func tripColumnPrecedence() throws {
        let text = """
        trip,trip_type,trip_start,trip_end,trip_currency,trip_status,kind,date,name,category,amount,currency,rate,paid_by,split,note
        Ohrid,,,,,,person,,Ana,,,,,,,
        ohrid ,household,2026-07-01,,,,person,,Marko,,,,,,,
        OHRID,event,2026-06-01,2026-07-05,,archived,purchase,2026-07-02 10:00,Boat,,1230,MKD,,Ana,Ana; Marko,
        Ohrid,,,,USD,,trip,,,,,,,,,
        Lake,,,,,,purchase,2026-07-02 10:00,Fish,,20.00,EUR,,Ana,Ana,
        """
        let result = try plan(text)
        #expect(result.trips.count == 2)
        let ohrid = result.trips[0]
        #expect(ohrid.name == "Ohrid", "the first spelling")
        #expect(ohrid.type == .household)
        #expect(ohrid.start == DelimeCSV.day("2026-07-01", timeZone: skopje))
        #expect(ohrid.end == DelimeCSV.day("2026-07-05", timeZone: skopje))
        #expect(ohrid.isArchived)
        #expect(ohrid.currencyCode == "USD", "trip_currency wins over the first row's currency")
        #expect(ohrid.entries.first?.fix == .missingRate(currency: "MKD"))
        let lake = result.trips[1]
        #expect(lake.currencyCode == "EUR", "default: the first row's currency")
        #expect(lake.type == .other)
        #expect(!lake.isArchived)
    }

    @Test func duplicatesOfWhatsAlreadyInDelime() throws {
        let ana = PersonRef(id: UUID(), name: "Ana"), marko = PersonRef(id: UUID(), name: "Marko")
        let date = try #require(DelimeCSV.date("2026-09-09 12:20", timeZone: skopje))
        let existing = ExistingTrip(
            id: UUID(), name: "Thassos, Greece", currencyCode: "EUR", people: [ana, marko],
            costs: [CostShares(payers: [Share(personID: marko.id, amountMinor: 9000)],
                               splits: [Share(personID: ana.id, amountMinor: 4500), Share(personID: marko.id, amountMinor: 4500)])],
            payments: [],
            entryKeys: [
                EntryKey(isPayment: false, date: date.addingTimeInterval(30), amount: Money(minorUnits: 9000, currency: "EUR"),
                         name: "gas", payers: ["Marko"], splits: ["marko", "ANA"]),
            ]
        )
        let text = file([
            "purchase,2026-09-09 12:20,Gas,,90.00,EUR,,Marko,Ana; Marko,",
            "purchase,2026-09-09 12:21,Gas,,90.00,EUR,,Marko,Ana; Marko,",
            "purchase,2026-09-09 12:20,Gas,,90.00,EUR,,Ana,Ana; Marko,",
            "purchase,2026-09-09 12:20,Gas,,90.00,EUR,,Marko,Ana; Marko,",
        ], trip: "\"thassos, greece\"")
        let result = try plan(text, existing: [existing])
        let trip = result.trips[0]
        #expect(trip.existing?.id == existing.id)
        #expect(trip.name == "Thassos, Greece")
        #expect(trip.people.map(\.id) == [ana.id, marko.id], "matched by name, nobody new")
        #expect(trip.entries.map(\.isDuplicate) == [true, false, false, true], "rows in one file don't duplicate each other")
        #expect(result.defaultIncluded == [3, 4])
        let preview = trip.preview(including: result.defaultIncluded)
        #expect(preview.purchases == 2)
        #expect(preview.totalMinor == 27000)
    }

    @Test func aPaymentInAnotherCurrencyIsADuplicateByItsTripAmount() throws {
        let eva = PersonRef(id: UUID(), name: "Eva"), marko = PersonRef(id: UUID(), name: "Marko")
        let date = try #require(DelimeCSV.date("2026-09-09 12:20", timeZone: skopje))
        let existing = ExistingTrip(
            id: UUID(), name: "Trip", currencyCode: "MKD", people: [eva, marko], costs: [], payments: [],
            entryKeys: [EntryKey(isPayment: true, date: date, amount: Money(minorUnits: 615, currency: "MKD"), name: "",
                                 payers: ["Eva"], splits: ["Marko"])]
        )
        let result = try plan(file(["settlement,2026-09-09 12:20,,,10.00,EUR,61.5,Eva,Marko,"], currency: "MKD"), existing: [existing])
        #expect(result.trips[0].entries.map(\.isDuplicate) == [true], "saved as 615 ден, so importing the file again skips it")
    }

    @Test func aStrayQuoteInsideAFieldIsText() throws {
        let lines = try DelimeCSV.parse(file([
            "purchase,2026-09-09 12:20,Pizza 12\" family,,20.00,EUR,,Ana,Ana,",
            "purchase,2026-09-09 12:30,Wine,,8.00,EUR,,Ana,Ana,",
        ]))
        #expect(lines.filter { $0.kind == "purchase" }.map(\.name) == ["Pizza 12\" family", "Wine"])
    }

    @Test func fileRatesApplyOnlyToTheSameTripCurrency() throws {
        let existing = ExistingTrip(id: UUID(), name: "Trip", currencyCode: "MKD", people: [], costs: [], payments: [], entryKeys: [])
        let entries = try plan(file(["purchase,2026-09-10,X,,10.00,EUR,99,Ana,Ana,"]), existing: [existing]).trips[0].entries
        guard case .purchase(let p)? = entries[0].entry else { Issue.record("unreadable"); return }
        #expect(p.rate == Decimal(string: "61.5"), "the file's rate is per EUR trips; typed rates apply")
        #expect(p.tripAmountMinor == 615)
    }

    @Test func peopleInOrderOfFirstAppearance() throws {
        let result = try plan(file([
            "person,,Eva,,,,,,,",
            "purchase,2026-09-10,X,,10.00,EUR,,Ana,eva; Marko,",
            "settlement,2026-09-10,,,1.00,EUR,,Ivan,Ana,",
            "person,,ANA,,,,,,,",
        ]))
        #expect(result.trips[0].people.map(\.name) == ["Eva", "Ana", "Marko", "Ivan"])
    }
}

@Suite struct CSVExportTests {
    /// A purchase and its trip-currency value as export would hand it over.
    func purchase(_ date: String, _ name: String, _ category: String, _ amount: Money, rate: String? = nil, trip: String = "EUR",
                  payers: [(String, Int64)], splits: [(String, Int64)], note: String = "") -> ResolvedEntry {
        let rate = rate.flatMap { Decimal(string: $0) }
        let tripAmount = rate.flatMap { CurrencyConverter.convert(amount, rate: $0, to: trip)?.minorUnits } ?? amount.minorUnits
        return .purchase(ImportedPurchase(
            date: DelimeCSV.date(date, timeZone: skopje)!, name: name, category: category, amount: amount, rate: rate,
            tripAmountMinor: tripAmount, payers: payers.map { NamedAmount(name: $0.0, amountMinor: $0.1) },
            splits: splits.map { NamedAmount(name: $0.0, amountMinor: $0.1) },
            splitMode: .exact, note: note
        ))
    }

    var trips: [ExportTrip] {
        [
            ExportTrip(
                name: "Thassos, Greece", type: .vacation, start: DelimeCSV.day("2026-09-09", timeZone: skopje),
                end: DelimeCSV.day("2026-09-13", timeZone: skopje), currencyCode: "EUR", isArchived: false,
                people: ["Ana", "Marko", "Eva", "Ivan \"Vanjo\""],
                entries: [
                    purchase("2026-09-09 12:20", "Gas", "Transport", Money(minorUnits: 9000, currency: "EUR"),
                             payers: [("Marko", 9000)], splits: [("Ana", 4500), ("Marko", 4500)]),
                    purchase("2026-09-11 10:40", "Kafe, \"Aroma\"", "Coffee stops", Money(minorUnits: 1230, currency: "MKD"), rate: "0.01626",
                             payers: [("Ana", 1230)], splits: [("Ana", 615), ("Marko", 615)], note: "two\nlines"),
                    .payment(ImportedPayment(date: DelimeCSV.date("2026-09-15 10:02", timeZone: skopje)!,
                                             amount: Money(minorUnits: 3227, currency: "EUR"), rate: nil, tripAmountMinor: 3227,
                                             from: "Eva", to: "Marko", note: "cash")),
                ]
            ),
            // A trip with no purchases and a person with no activity.
            ExportTrip(name: "Skopje flat", type: .household, start: nil, end: nil, currencyCode: "MKD", isArchived: true,
                       people: ["Ana", "Bojan"], entries: []),
        ]
    }

    @Test func writesTheFormat() {
        let text = DelimeCSV.write(trips, timeZone: skopje)
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines[0] == DelimeCSV.columns.joined(separator: ","))
        #expect(lines[1] == "\"Thassos, Greece\",vacation,2026-09-09,2026-09-13,EUR,active,trip,,,,,,,,,")
        #expect(lines[2] == "\"Thassos, Greece\",,,,,,person,,Ana,,,,,,,")
        #expect(lines[6] == "\"Thassos, Greece\",,,,,,purchase,2026-09-09 12:20,Gas,Transport,90.00,EUR,,Marko=90.00,Ana=45.00; Marko=45.00,")
        #expect(lines[7].contains(",1230,MKD,0.01626,Ana=1230,Ana=615; Marko=615,"))
        #expect(text.contains("settlement,2026-09-15 10:02,,,32.27,EUR,,Eva,Marko,cash"))
        #expect(text.contains("\"Skopje flat\"") == false && text.contains("Skopje flat,household,,,MKD,archived,trip"))
    }

    /// Export → import → export gives the same file.
    @Test func roundTripsUnchanged() throws {
        let first = DelimeCSV.write(trips, timeZone: skopje)
        let result = try plan(first, rates: RateTable(home: "MKD", rates: [:]))
        #expect(result.entries.allSatisfy { $0.fix == nil })
        #expect(result.trips.map(\.people.count) == [4, 2])
        let again = result.trips.map { trip in
            ExportTrip(name: trip.name, type: trip.type, start: trip.start, end: trip.end, currencyCode: trip.currencyCode,
                       isArchived: trip.isArchived, people: trip.people.map(\.name), entries: trip.entries.compactMap(\.entry))
        }
        #expect(DelimeCSV.write(again, timeZone: skopje) == first)
    }

    @Test func fileNames() {
        let date = DelimeCSV.date("2026-11-27 09:00", timeZone: skopje)!
        #expect(DelimeCSV.fileName(date: date, timeZone: skopje) == "Delime 2026-11-27.csv")
        #expect(DelimeCSV.fileName(trip: "Thassos, Greece") == "Delime – Thassos, Greece.csv")
    }
}

/// KICKOFF §3.6: the converted Android data must import with every count, total and balance
/// matching what the Android Settle screen showed. Runs only when the private files exist; messages
/// name trips and people by position, never by name or amount.
@Suite struct GoldenImportTests {
    static let imports = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("imports")
    static var filesExist: Bool {
        ["android-trips.csv", "android-expected.json"].allSatisfy {
            FileManager.default.fileExists(atPath: imports.appendingPathComponent($0).path)
        }
    }

    struct Expected: Decodable {
        struct Trip: Decodable {
            let trip: String, currency: String, purchases: Int, settlements: Int, total: String
            let people: [Person]
        }
        struct Person: Decodable { let name: String, paid: String, share: String, net: String }
        let trips: [Trip]
    }

    static func minor(_ text: String, _ currency: String) -> Int64? {
        let negative = text.hasPrefix("-")
        guard case .money(let money) = DelimeCSV.amount(negative ? String(text.dropFirst()) : text, currency: currency) else { return nil }
        return negative ? -money.minorUnits : money.minorUnits
    }

    @Test(.enabled(if: filesExist, "imports/android-trips.csv and android-expected.json aren't here"))
    func androidDataMatchesTheSettleScreen() throws {
        let text = try String(contentsOf: Self.imports.appendingPathComponent("android-trips.csv"), encoding: .utf8)
        let expected = try JSONDecoder().decode(Expected.self, from: Data(contentsOf: Self.imports.appendingPathComponent("android-expected.json")))
        let result = ImportPlanner.plan(try DelimeCSV.parse(text), existing: [], rates: mkdRates, defaultCurrency: "EUR")

        let fixes = result.entries.filter { $0.fix != nil }.count
        #expect(fixes == 0, "\(fixes) rows need a fix")
        #expect(result.trips.count == expected.trips.count, "trip count")
        for (index, want) in expected.trips.enumerated() {
            guard let trip = result.trips.first(where: { $0.key == DelimeCSV.key(want.trip) }) else {
                Issue.record("trip \(index + 1) is missing")
                continue
            }
            let preview = trip.preview(including: result.defaultIncluded)
            let currencyMatches = trip.currencyCode == want.currency
            #expect(currencyMatches, "trip \(index + 1) currency")
            let countsMatch = preview.purchases == want.purchases && preview.payments == want.settlements
            #expect(countsMatch, "trip \(index + 1) purchase and payment counts")
            let totalMatches = preview.totalMinor == Self.minor(want.total, want.currency)
            #expect(totalMatches, "trip \(index + 1) total")
            let peopleCountMatches = trip.people.count == want.people.count
            #expect(peopleCountMatches, "trip \(index + 1) people count")
            for (personIndex, person) in want.people.enumerated() {
                guard let got = trip.person(named: person.name).flatMap({ ref in preview.balances.first { $0.personID == ref.id } }) else {
                    Issue.record("trip \(index + 1) person \(personIndex + 1) is missing")
                    continue
                }
                let paid = got.paid == Self.minor(person.paid, want.currency)
                let share = got.share == Self.minor(person.share, want.currency)
                let net = got.net == Self.minor(person.net, want.currency)
                #expect(paid, "trip \(index + 1) person \(personIndex + 1) paid")
                #expect(share, "trip \(index + 1) person \(personIndex + 1) share")
                #expect(net, "trip \(index + 1) person \(personIndex + 1) net")
            }
        }
    }
}
