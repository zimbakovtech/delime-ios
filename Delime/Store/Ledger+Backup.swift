import DelimeCore
import Foundation
import OSLog
import SwiftData

/// Backups (SPEC §5.8): every model plus the settings they carry.
extension Ledger {
    var hasTrips: Bool { ((try? context.fetchCount(FetchDescriptor<Trip>())) ?? 0) > 0 }

    /// The whole store. A manual export embeds the receipt photos; an automatic backup leaves them
    /// out (they go to the Receipts folder beside it).
    func makeBackup(now: Date = .now, embedImages: Bool) throws -> BackupDocument {
        let categories = categories(includingArchived: true).map {
            BackupDocument.CategoryRecord(id: $0.id, name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex,
                                          sortIndex: $0.sortIndex, isArchived: $0.isArchived, builtInKey: $0.builtInKey)
        }
        let trips = try context.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.createdAt)])).map { trip in
            BackupDocument.TripRecord(
                id: trip.id, name: trip.name, type: trip.typeRaw, currencyCode: trip.currencyCode, startDate: trip.startDate,
                endDate: trip.endDate, colorIndex: trip.colorIndex, isArchived: trip.isArchived, simplifyDebts: trip.simplifyDebts,
                createdAt: trip.createdAt, updatedAt: trip.updatedAt,
                people: trip.sortedPeople.map { .init(id: $0.id, name: $0.name, colorIndex: $0.colorIndex, sortIndex: $0.sortIndex) },
                purchases: trip.purchases.sorted { $0.createdAt < $1.createdAt }.map { purchase in
                    .init(id: purchase.id, name: purchase.name, amountMinor: purchase.amountMinor, currencyCode: purchase.currencyCode,
                          rateToTrip: purchase.rateToTrip, tripAmountMinor: purchase.tripAmountMinor, date: purchase.date,
                          note: purchase.note, splitMode: purchase.splitModeRaw, payers: purchase.payers, splits: purchase.splits,
                          categoryID: purchase.category?.id, source: purchase.sourceRaw, createdAt: purchase.createdAt,
                          updatedAt: purchase.updatedAt,
                          receipts: purchase.receipts.sorted { $0.createdAt < $1.createdAt }.map { receipt in
                              .init(id: receipt.id, fileName: receipt.fileName, createdAt: receipt.createdAt,
                                    imageData: embedImages ? ReceiptStore.data(for: receipt.fileName) : nil)
                          })
                },
                payments: trip.payments.sorted { $0.createdAt < $1.createdAt }.compactMap { payment in
                    guard let from = payment.from?.id, let to = payment.to?.id else { return nil }
                    return .init(id: payment.id, fromID: from, toID: to, amountMinor: payment.amountMinor, date: payment.date,
                                 note: payment.note, createdAt: payment.createdAt)
                }
            )
        }
        let rates = Settings.defaults.dictionary(forKey: Settings.Key.rates) as? [String: String] ?? [:]
        return BackupDocument(
            exportedAt: now,
            settings: .init(homeCurrency: Settings.homeCurrency, showHomeCurrency: Settings.showHomeCurrency, rates: rates,
                            lockMode: Settings.lockMode.rawValue),
            categories: categories, trips: trips
        )
    }

    struct RestoreSummary: Equatable {
        var trips = 0
        var purchases = 0
        var photos = 0
        var missingPhotos = 0
    }

    /// Replaces all data with a validated backup. Photos are written first (from `image`), then the
    /// old models go and the backup's come in with their ids. A receipt whose photo can't be found
    /// is left out. Settings follow once everything saved.
    func restore(_ document: BackupDocument, image: (BackupDocument.ReceiptRecord) -> Data?) throws -> RestoreSummary {
        var summary = RestoreSummary()
        var restored: Set<UUID> = []
        for receipt in document.trips.flatMap(\.purchases).flatMap(\.receipts) {
            if let data = image(receipt), (try? ReceiptStore.write(jpeg: data, fileName: receipt.fileName)) != nil {
                restored.insert(receipt.id)
                summary.photos += 1
            } else {
                summary.missingPhotos += 1
            }
        }

        // Out with the old (object by object, Tally #29), saved before the backup's same ids come in.
        for trip in (try? context.fetch(FetchDescriptor<Trip>())) ?? [] {
            for purchase in trip.purchases { context.delete(purchase) }
            for payment in trip.payments { context.delete(payment) }
            for person in trip.people { context.delete(person) }
            context.delete(trip)
        }
        for category in (try? context.fetch(FetchDescriptor<Category>())) ?? [] { context.delete(category) }
        try save()

        var categories: [UUID: Category] = [:]
        for record in document.categories {
            let category = Category(id: record.id, name: record.name, symbol: record.symbol, colorIndex: record.colorIndex,
                                    sortIndex: record.sortIndex, isArchived: record.isArchived, builtInKey: record.builtInKey)
            context.insert(category)
            categories[record.id] = category
        }
        for record in document.trips {
            let trip = Trip(id: record.id, name: record.name, type: TripType(rawValue: record.type) ?? .other,
                            currencyCode: record.currencyCode, startDate: record.startDate, endDate: record.endDate,
                            colorIndex: record.colorIndex, isArchived: record.isArchived, createdAt: record.createdAt)
            trip.simplifyDebts = record.simplifyDebts
            context.insert(trip)
            var people: [UUID: Person] = [:]
            for person in record.people {
                let model = Person(id: person.id, name: person.name, colorIndex: person.colorIndex, sortIndex: person.sortIndex)
                context.insert(model)
                model.trip = trip
                people[person.id] = model
            }
            for purchase in record.purchases {
                let model = Purchase(
                    id: purchase.id, name: purchase.name, amount: Money(minorUnits: purchase.amountMinor, currency: purchase.currencyCode),
                    rateToTrip: purchase.rateToTrip, tripAmountMinor: purchase.tripAmountMinor, date: purchase.date, note: purchase.note,
                    splitMode: SplitMode(rawValue: purchase.splitMode) ?? .exact, payers: purchase.payers, splits: purchase.splits,
                    category: purchase.categoryID.flatMap { categories[$0] }, source: PurchaseSource(rawValue: purchase.source) ?? .manual,
                    createdAt: purchase.createdAt
                )
                model.updatedAt = purchase.updatedAt
                context.insert(model)
                model.trip = trip
                for receipt in purchase.receipts where restored.contains(receipt.id) {
                    let photo = Receipt(id: receipt.id, fileName: receipt.fileName, createdAt: receipt.createdAt)
                    context.insert(photo)
                    photo.purchase = model
                }
                summary.purchases += 1
            }
            for payment in record.payments {
                guard let from = people[payment.fromID], let to = people[payment.toID] else { continue }
                let model = Payment(id: payment.id, from: from, to: to, amountMinor: payment.amountMinor, date: payment.date,
                                    note: payment.note, createdAt: payment.createdAt)
                context.insert(model)
                model.trip = trip
            }
            trip.updatedAt = record.updatedAt
            summary.trips += 1
        }
        try save()
        try ensureBuiltInCategories()

        Settings.homeCurrency = document.settings.homeCurrency
        Settings.showHomeCurrency = document.settings.showHomeCurrency
        Settings.rates = document.settings.rates
        Settings.lockMode = Settings.LockMode(rawValue: document.settings.lockMode) ?? .afterFiveMinutes
        let referenced = Set(((try? context.fetch(FetchDescriptor<Receipt>())) ?? []).map(\.fileName))
        ReceiptStore.removeOrphans(keeping: referenced)
        Logger.backup.info("Restored \(summary.trips) trips, \(summary.photos) photos")
        return summary
    }
}
