#if DEBUG
import DelimeCore
import OSLog
import SwiftData
import UIKit

/// Three demo trips that together use every split mode, several payers, two currencies in one
/// trip, recorded payments and receipt photos: a EUR beach trip with 4 people, an MKD household,
/// and an archived USD trip with some EUR purchases.
@MainActor
enum DemoData {
    static func reseed(context: ModelContext, withPhotos: Bool = true) {
        do {
            let ledger = Ledger(context: context)
            try ledger.deleteAllData()
            try seed(ledger, withPhotos: withPhotos)
        } catch {
            Logger.store.error("Demo seed failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func seed(_ ledger: Ledger, withPhotos: Bool) throws {
        if Settings.rateTable.homeRate(of: "USD") == nil { Settings.setRate(Decimal(57), for: "USD") }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func day(_ offset: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
            calendar.date(byAdding: DateComponents(day: offset, hour: hour, minute: minute), to: today) ?? today
        }
        func cents(_ value: Int64, _ currency: String) -> Money { Money(minorUnits: value, currency: currency) }

        // Thassos: EUR, four people.
        let thassos = try ledger.addTrip(.init(name: "Thassos, Greece", type: .vacation, currencyCode: "EUR",
                                               startDate: day(-5), endDate: day(-1), colorIndex: 6))
        let (ana, marko, eva, ivan) = try (ledger.addPerson(named: "Ana", to: thassos), ledger.addPerson(named: "Marko", to: thassos),
                                           ledger.addPerson(named: "Eva", to: thassos), ledger.addPerson(named: "Ivan Petrov", to: thassos))
        let four = [ana, marko, eva, ivan]
        func add(_ trip: Trip, _ name: String, _ category: BuiltInCategory, _ amount: Money, rate: Decimal? = nil, date: Date,
                 payers: [(Person, Int64)], split: Split, note: String = "", photo: [String]? = nil) throws {
            let splits = split.portions(total: amount.minorUnits)
            var draft = Ledger.PurchaseDraft(amount: amount)
            draft.name = name
            draft.rateToTrip = rate
            draft.date = date
            draft.note = note
            draft.splitMode = split.mode
            draft.payers = payers.map { Portion(personID: $0.0.id, amountMinor: $0.1) }
            draft.splits = splits
            draft.categoryID = ledger.category(category)?.id
            if withPhotos, let photo, let data = receiptImage(lines: photo), let name = try? ReceiptStore.save(imageData: data) {
                draft.receiptFileNames = [name]
            }
            try ledger.addPurchase(draft, to: trip)
        }

        try add(thassos, "Gas", .transport, cents(9000, "EUR"), date: day(-5, 12, 20), payers: [(marko, 9000)], split: .equal(four))
        try add(thassos, "Dinner at the harbour", .food, cents(6100, "EUR"), date: day(-5, 21, 5), payers: [(eva, 4000), (ivan, 2100)],
                split: .equal(four), photo: ["TAVERNA O GIANNIS", "Potos, Thassos", "", "Horiatiki        9,50", "Kalamari        14,00",
                                             "Souvlaki x4     12,00", "Mythos x3       13,50", "Tzatziki         4,50",
                                             "Wine 1L         7,50", "", "SYNOLO          61,00 EUR"])
        try add(thassos, "Kafe", .drinks, cents(1230, "MKD"), rate: Settings.rateTable.rate(from: "MKD", to: "EUR"), date: day(-4, 10, 40),
                payers: [(ana, 1230)], split: .equal([ana, marko]), note: "At the border")
        try add(thassos, "Apartment", .accommodation, cents(48000, "EUR"), date: day(-4, 14), payers: [(ana, 48000)],
                split: .exact([(ana, 15000), (marko, 15000), (eva, 9000), (ivan, 9000)]), note: "Eva and Ivan left a day early",
                photo: ["Villa Sofia", "Limenaria", "", "4 nights x 120,00", "", "TOTAL          480,00 EUR"])
        try add(thassos, "Groceries", .groceries, cents(3840, "EUR"), date: day(-3, 18, 30), payers: [(ivan, 3840)],
                split: .percent([(ana, 4000), (marko, 2000), (eva, 2000), (ivan, 2000)]))
        try add(thassos, "Boat trip", .activities, cents(12000, "EUR"), date: day(-2, 9, 30), payers: [(marko, 12000)],
                split: .shares([(ana, 1), (marko, 1), (eva, 1), (ivan, 2)]))
        try add(thassos, "Sunbeds", .activities, cents(2000, "EUR"), date: day(-2, 11), payers: [(eva, 2000)], split: .equal([eva, ivan]))
        try add(thassos, "Gift for Eva's mother", .shopping, cents(1550, "EUR"), date: day(-1, 17), payers: [(ana, 1550)], split: .exact([(eva, 1550)]))
        let souvenirs = try ledger.addCategory(name: "Souvenirs", symbol: "gift.fill", colorIndex: 2)
        var magnets = Ledger.PurchaseDraft(amount: cents(800, "EUR"))
        magnets.name = "Magnets"
        magnets.date = day(-1, 16)
        magnets.payers = [Portion(personID: eva.id, amountMinor: 800)]
        magnets.splits = Split.equal([ana, eva]).portions(total: 800)
        magnets.categoryID = souvenirs.id
        try ledger.addPurchase(magnets, to: thassos)
        let ski = try ledger.addCategory(name: "Ski passes", symbol: "mountain.2.fill", colorIndex: 7)
        try ledger.setArchived(ski, true)
        try ledger.addPayment(from: ivan, to: marko, amountMinor: 2000, date: day(-1, 20), note: "cash", in: thassos)

        // Skopje flat: MKD household.
        let flat = try ledger.addTrip(.init(name: "Skopje flat", type: .household, currencyCode: "MKD", colorIndex: 4))
        let (ana2, bojan, sara) = try (ledger.addPerson(named: "Ana", to: flat), ledger.addPerson(named: "Bojan", to: flat),
                                       ledger.addPerson(named: "Sara", to: flat))
        let three = [ana2, bojan, sara]
        try add(flat, "Rent", .accommodation, cents(24000, "MKD"), date: day(-20, 9), payers: [(bojan, 24000)], split: .equal(three))
        try add(flat, "Electricity", .other, cents(3100, "MKD"), date: day(-12, 19), payers: [(sara, 3100)],
                split: .shares([(ana2, 1), (bojan, 2), (sara, 1)]), note: "Bojan's heater")
        try add(flat, "Vero", .groceries, cents(2340, "MKD"), date: day(-6, 18, 10), payers: [(ana2, 2340)], split: .equal(three))
        try add(flat, "Internet", .other, cents(1500, "MKD"), date: day(-3, 10), payers: [(bojan, 1000), (sara, 500)], split: .equal(three))
        try add(flat, "Cleaning supplies", .groceries, cents(860, "MKD"), date: day(0, 9, 15), payers: [(sara, 860)],
                split: .exact([(ana2, 300), (bojan, 300), (sara, 260)]))
        try ledger.addPayment(from: ana2, to: bojan, amountMinor: 5000, date: day(-2, 21), note: "Revolut", in: flat)

        // New York: archived, USD with EUR purchases.
        let newYork = try ledger.addTrip(.init(name: "New York", type: .vacation, currencyCode: "USD",
                                               startDate: day(-230), endDate: day(-223), colorIndex: 8))
        let (ana3, marko3, dimitar) = try (ledger.addPerson(named: "Ana", to: newYork), ledger.addPerson(named: "Marko", to: newYork),
                                           ledger.addPerson(named: "Dimitar", to: newYork))
        let trio = [ana3, marko3, dimitar]
        try add(newYork, "Hotel", .accommodation, cents(84000, "USD"), date: day(-230, 15), payers: [(dimitar, 84000)], split: .equal(trio))
        try add(newYork, "Flight upgrade", .transport, cents(12000, "EUR"), rate: Settings.rateTable.rate(from: "EUR", to: "USD"),
                date: day(-230, 8), payers: [(marko3, 12000)], split: .equal([marko3, ana3]))
        try add(newYork, "Broadway tickets", .activities, cents(39000, "USD"), date: day(-228, 19), payers: [(ana3, 20000), (marko3, 19000)],
                split: .equal(trio))
        try add(newYork, "Dinner", .food, cents(14560, "USD"), date: day(-227, 21), payers: [(dimitar, 14560)],
                split: .percent([(ana3, 3000), (marko3, 3000), (dimitar, 4000)]))
        try add(newYork, "Museum", .activities, cents(7500, "EUR"), rate: Settings.rateTable.rate(from: "EUR", to: "USD"),
                date: day(-226, 11), payers: [(ana3, 7500)], split: .equal(trio))
        try ledger.addPayment(from: marko3, to: dimitar, amountMinor: 15000, date: day(-222, 10), note: "", in: newYork)
        try ledger.setArchived(newYork, true)
        // The beach trip stays first in the list.
        thassos.updatedAt = .now
        try ledger.save()
    }

    /// A CSV for Import screenshots and the developer menu: the beach trip as exported (so its rows
    /// are already in Delime), plus a new trip with a row that needs a fix and rows filed as Other.
    static func importFixture(context: ModelContext) -> URL? {
        let trips = (try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.name == "Thassos, Greece" }))) ?? []
        var text = DelimeCSV.write(Ledger.exportTrips(trips))
        text += """
        Ohrid weekend,vacation,2026-10-10,2026-10-12,MKD,active,trip,,,,,,,,,\r
        Ohrid weekend,,,,,,purchase,2026-10-10 13:05,Gorivo,,2460,MKD,,Bojan,Ana; Bojan; Sara,\r
        Ohrid weekend,,,,,,purchase,2026-10-10 20:40,Vecera,,3870,MKD,,Sara,Ana; Bojan; Sara,\r
        Ohrid weekend,,,,,,purchase,2026-10-11 10:15,Kafe,,540.50,MKD,,Ana,Ana; Bojan; Sara,\r
        Ohrid weekend,,,,,,purchase,2026-10-11 16:30,Boat,Activities,1200,MKD,,Ana=600; Bojan=500,Ana; Bojan; Sara,\r
        Ohrid weekend,,,,,,settlement,2026-10-12 18:00,,,1000,MKD,,Sara,Bojan,cash\r

        """
        let url = FileManager.default.temporaryDirectory.appending(path: "Delime sample.csv")
        return (try? Data(text.utf8).write(to: url, options: .atomic)).map { url }
    }

    /// The bundled sample for "Open the receipt scan" (drawn in DEBUG, so Release carries no sample).
    static var sampleReceipt: Data? {
        receiptImage(lines: ["TAVERNA TO LIMANAKI", "Limenaria, Thassos", "", "Choriatiki          9,50", "Kalamarakia        14,00",
                             "Souvlaki x2        12,00", "Mythos x3          13,50", "", "SYNOLO       49,00 EUR", "", "11/09/2026 21:47"])
    }

    enum Split {
        case equal([Person]), exact([(Person, Int64)]), percent([(Person, Int64)]), shares([(Person, Int64)])

        var mode: SplitMode {
            switch self {
            case .equal: .equal
            case .exact: .exact
            case .percent: .percent
            case .shares: .shares
            }
        }

        func portions(total: Int64) -> [Portion] {
            switch self {
            case .equal(let people):
                zip(people, SplitMath.equal(total, count: people.count)).map { Portion(personID: $0.id, amountMinor: $1) }
            case .exact(let items):
                items.map { Portion(personID: $0.0.id, amountMinor: $0.1) }
            case .percent(let items):
                zip(items, SplitMath.byPercent(total, basisPoints: items.map(\.1))).map { Portion(personID: $0.0.id, amountMinor: $1, weight: $0.1) }
            case .shares(let items):
                zip(items, SplitMath.byShares(total, shares: items.map(\.1))).map { Portion(personID: $0.0.id, amountMinor: $1, weight: $0.1) }
            }
        }
    }

    /// A paper receipt drawn with the given lines, as JPEG.
    static func receiptImage(lines: [String]) -> Data? {
        let size = CGSize(width: 600, height: 120 + lines.count * 44)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(white: 0.96, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 26, weight: .medium), .foregroundColor: UIColor(white: 0.15, alpha: 1),
            ]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 40, y: 60 + index * 44), withAttributes: attributes)
            }
        }
        return image.jpegData(compressionQuality: 0.85)
    }
}

/// An in-memory store with the demo trips, for previews.
@MainActor
enum PreviewData {
    static let container: ModelContainer = {
        // shortcut: previews only; an in-memory store doesn't fail.
        let container = try! DelimeContainer.make(inMemory: true)
        let ledger = Ledger(context: container.mainContext)
        try? ledger.ensureBuiltInCategories()
        try? DemoData.seed(ledger, withPhotos: false)
        return container
    }()

    static var trip: Trip? {
        try? container.mainContext.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])).first
    }
}
#endif
