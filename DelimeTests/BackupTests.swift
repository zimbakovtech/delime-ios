import DelimeCore
import Foundation
import SwiftData
import Testing
import UIKit
@testable import Delime

@MainActor @Suite(.serialized) struct BackupRestoreTests {
    /// A trip with a converted purchase, a payment, a custom category and one receipt photo.
    func seeded() throws -> (ledger: Ledger, photo: String) {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Thassos", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip), marko = try ledger.addPerson(named: "Marko", to: trip)
        let souvenirs = try ledger.addCategory(name: "Souvenirs", symbol: "gift.fill", colorIndex: 2)
        let photo = try ReceiptStore.save(imageData: try #require(Self.jpeg))
        var kafe = draft(Money(minorUnits: 1230, currency: "MKD"), payers: [(ana, 1230)], splits: [(ana, 615), (marko, 615)],
                         rate: Decimal(string: "0.01626"), name: "Kafe")
        kafe.categoryID = souvenirs.id
        kafe.receiptFileNames = [photo]
        try ledger.addPurchase(kafe, to: trip)
        try ledger.addPayment(from: marko, to: ana, amountMinor: 500, date: .now, note: "cash", in: trip)
        try ledger.setSimplifyDebts(trip, false)
        return (ledger, photo)
    }

    static let jpeg: Data? = {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
        return renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }.jpegData(compressionQuality: 0.8)
    }()

    @Test func exportAndRestoreBringEverythingBack() throws {
        let (source, photo) = try seeded()
        let data = try source.makeBackup(embedImages: true).encoded()
        let trip = try #require(try source.context.fetch(FetchDescriptor<Trip>()).first)
        let balances = trip.balances.map(\.net)

        ReceiptStore.delete(photo)
        let target = try makeLedger()
        let summary = try target.restore(try BackupDocument.decode(data)) { $0.imageData }
        #expect(summary == Ledger.RestoreSummary(trips: 1, purchases: 1, photos: 1, missingPhotos: 0))
        let restored = try #require(try target.context.fetch(FetchDescriptor<Trip>()).first)
        #expect(restored.id == trip.id)
        #expect(!restored.simplifyDebts)
        #expect(restored.balances.map(\.net) == balances)
        let kafe = try #require(restored.purchases.first)
        #expect(kafe.rateToTrip == "0.01626")
        #expect(kafe.category?.name == "Souvenirs")
        #expect(kafe.receipts.map(\.fileName) == [photo])
        #expect(ReceiptStore.data(for: photo) != nil, "the photo came back from the file")
        #expect(restored.payments.first?.note == "cash")
        #expect(target.categories().count == 9)
        ReceiptStore.delete(photo)
    }

    @Test func restoringOverTheSameDataKeepsPhotosStillOnThisIPhone() throws {
        let (ledger, photo) = try seeded()
        defer { ReceiptStore.delete(photo) }
        let balances = try #require(try ledger.context.fetch(FetchDescriptor<Trip>()).first).balances.map(\.net)
        let document = try ledger.makeBackup(embedImages: false)
        // "Restore without photos" on the same iPhone: every id already exists (DECISIONS #53).
        let summary = try ledger.restore(document) { _ in nil }
        #expect(summary == Ledger.RestoreSummary(trips: 1, purchases: 1, photos: 1, missingPhotos: 0))
        #expect(try ledger.context.fetch(FetchDescriptor<Trip>()).count == 1)
        #expect(try ledger.context.fetch(FetchDescriptor<Person>()).count == 2)
        #expect(try ledger.context.fetch(FetchDescriptor<Purchase>()).count == 1)
        #expect(try ledger.context.fetch(FetchDescriptor<Payment>()).count == 1)
        #expect(try ledger.context.fetch(FetchDescriptor<Receipt>()).map(\.fileName) == [photo])
        #expect(ledger.categories().count == 9)
        #expect(try #require(try ledger.context.fetch(FetchDescriptor<Trip>()).first).balances.map(\.net) == balances)
        #expect(ReceiptStore.exists(photo), "a restore doesn't sweep photo files")
    }

    @Test func aReceiptWithoutItsPhotoIsLeftOut() throws {
        let (source, photo) = try seeded()
        let document = try source.makeBackup(embedImages: false)
        ReceiptStore.delete(photo)
        let target = try makeLedger()
        let summary = try target.restore(document) { _ in nil }
        #expect(summary.missingPhotos == 1)
        #expect(try target.context.fetch(FetchDescriptor<Purchase>()).first?.receipts.isEmpty == true)
    }
}

/// Automatic backup into a real folder, through a real bookmark (Tally #246).
@MainActor @Suite(.serialized) struct AutomaticBackupTests {
    init() { AutoBackup.asksForNotifications = false }

    func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "DelimeBackupTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func writesTheBackupAndPhotosOnceAndPrunesByReference() async throws {
        defer { Settings.autoBackup = nil }
        let (ledger, photo) = try BackupRestoreTests().seeded()
        let url = try folder()
        let outcome = try await AutoBackup.turnOn(folder: url, ledger: ledger)
        #expect(outcome == .saved)
        let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
        let today = AutoBackupPolicy.fileName(for: .now, calendar: .current)
        #expect(names.contains(today))
        let receipt = try #require(try ledger.context.fetch(FetchDescriptor<Receipt>()).first)
        let photos = url.appending(path: "Receipts")
        #expect(FileManager.default.fileExists(atPath: photos.appending(path: "\(receipt.id.uuidString).jpg").path))
        let saved = try BackupDocument.decode(Data(contentsOf: url.appending(path: today)))
        #expect(saved.trips.first?.purchases.first?.receipts.first?.imageData == nil, "automatic backups don't embed photos")

        // An old backup that refers to a photo nobody has any more: both go once outside keeping.
        let old = "Delime Backup 2020-01-02.json"
        try Data(contentsOf: url.appending(path: today)).write(to: url.appending(path: old))
        let stray = "\(UUID().uuidString).jpg"
        try Data([1]).write(to: photos.appending(path: stray))
        #expect(await AutoBackup.backUp(ledger: ledger) == .saved, "the same setup replaces today's file")
        let after = try FileManager.default.contentsOfDirectory(atPath: url.path)
        #expect(after.contains(old), "the first backup of its month is kept")
        #expect(!FileManager.default.fileExists(atPath: photos.appending(path: stray).path), "no kept backup refers to it")
        #expect(FileManager.default.fileExists(atPath: photos.appending(path: "\(receipt.id.uuidString).jpg").path))
        ReceiptStore.delete(photo)
    }

    @Test func nothingIsWrittenWithoutTrips() async throws {
        defer { Settings.autoBackup = nil }
        let ledger = try makeLedger()
        let url = try folder()
        #expect(try await AutoBackup.turnOn(folder: url, ledger: ledger) == .notSaved)
        #expect(try FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty)
        #expect(Settings.autoBackup?.lastFailure == nil, "an empty store isn't a failure")
    }

    @Test func anotherSetupsFileOfTodayIsLeftAlone() async throws {
        defer { Settings.autoBackup = nil }
        let (ledger, photo) = try BackupRestoreTests().seeded()
        let url = try folder()
        let today = AutoBackupPolicy.fileName(for: .now, calendar: .current)
        try Data("theirs".utf8).write(to: url.appending(path: today))
        #expect(try await AutoBackup.turnOn(folder: url, ledger: ledger) == .alreadyThere)
        #expect(try String(contentsOf: url.appending(path: today), encoding: .utf8) == "theirs")
        ReceiptStore.delete(photo)
    }

    @Test func deleteAllTurnsAutomaticBackupOff() async throws {
        defer { Settings.autoBackup = nil }
        let (ledger, _) = try BackupRestoreTests().seeded()
        _ = try await AutoBackup.turnOn(folder: try folder(), ledger: ledger)
        #expect(Settings.autoBackup != nil)
        try ledger.deleteAllData()
        #expect(Settings.autoBackup == nil)
    }
}
