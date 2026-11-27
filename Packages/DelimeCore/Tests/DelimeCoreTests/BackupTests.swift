import Foundation
import Testing
@testable import DelimeCore

@Suite struct BackupDocumentTests {
    let ana = UUID(), marko = UUID(), food = UUID(), receipt = UUID()

    func document(imageData: Data? = Data([0xFF, 0xD8, 0xFF, 0xE0])) -> BackupDocument {
        let date = Date(timeIntervalSinceReferenceDate: 815_000_000.123456789)
        let purchase = BackupDocument.PurchaseRecord(
            id: UUID(), name: "Kafe", amountMinor: 1230, currencyCode: "MKD", rateToTrip: "0.01626", tripAmountMinor: 2000,
            date: date, note: "", splitMode: "equal",
            payers: [Portion(personID: ana, amountMinor: 1230)],
            splits: [Portion(personID: ana, amountMinor: 615), Portion(personID: marko, amountMinor: 615)],
            categoryID: food, source: "manual", createdAt: date, updatedAt: date,
            receipts: [.init(id: receipt, fileName: "\(receipt.uuidString).jpg", createdAt: date, imageData: imageData)]
        )
        let trip = BackupDocument.TripRecord(
            id: UUID(), name: "Thassos, Greece", type: "vacation", currencyCode: "EUR", startDate: date, endDate: nil,
            colorIndex: 6, isArchived: false, simplifyDebts: false, createdAt: date, updatedAt: date,
            people: [.init(id: ana, name: "Ana", colorIndex: 0, sortIndex: 0), .init(id: marko, name: "Marko", colorIndex: 1, sortIndex: 1)],
            purchases: [purchase],
            payments: [.init(id: UUID(), fromID: marko, toID: ana, amountMinor: 1000, date: date, note: "cash", createdAt: date)]
        )
        return BackupDocument(
            exportedAt: date,
            settings: .init(homeCurrency: "MKD", showHomeCurrency: true, rates: ["EUR": "61.5"], lockMode: "afterFiveMinutes"),
            categories: [.init(id: food, name: "Food", symbol: "fork.knife", colorIndex: 1, sortIndex: 0, isArchived: false, builtInKey: "food")],
            trips: [trip]
        )
    }

    @Test func roundTripsExactly() throws {
        let original = document()
        let data = try original.encoded()
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"format\" : \"delime-ios-backup\""))
        #expect(text.contains("\"version\" : 1"))
        #expect(try BackupDocument.decode(data) == original)
    }

    @Test func embeddedAndFolderReceipts() throws {
        let embedded = try BackupDocument.decode(document().encoded())
        #expect(embedded.trips[0].purchases[0].receipts[0].imageData == Data([0xFF, 0xD8, 0xFF, 0xE0]))
        let folder = try BackupDocument.decode(document(imageData: nil).encoded())
        #expect(folder.trips[0].purchases[0].receipts[0].imageData == nil)
        #expect(folder.trips[0].purchases[0].receipts[0].fileName == "\(receipt.uuidString).jpg")
    }

    @Test func refusesNewerVersions() throws {
        var newer = document()
        newer.version = 2
        #expect(throws: BackupError.newerVersion(2)) { try BackupDocument.decode(newer.encoded()) }
    }

    @Test func refusesFilesThatArentDelimeBackups() {
        let flutter = #"{"format":"delime-backup","version":1,"created_at":1,"trips":[]}"#
        for text in [flutter, "{}", "[]", "not json", #"{"format":"delime-ios-backup"}"#] {
            #expect(throws: BackupError.notDelimeBackup) { try BackupDocument.decode(Data(text.utf8)) }
        }
    }

    @Test func refusesDamagedContent() throws {
        var broken = document()
        broken.trips[0].purchases[0].splits[0].personID = UUID() // not a trip member
        #expect(throws: BackupError.damaged) { try BackupDocument.decode(broken.encoded()) }

        var unbalanced = document()
        unbalanced.trips[0].purchases[0].payers[0].amountMinor = 1229
        #expect(throws: BackupError.damaged) { try BackupDocument.decode(unbalanced.encoded()) }

        var path = document()
        path.trips[0].purchases[0].receipts[0].fileName = "../../Library/x.jpg"
        #expect(throws: BackupError.damaged) { try BackupDocument.decode(path.encoded()) }

        var missingCategory = document()
        missingCategory.categories = []
        #expect(throws: BackupError.damaged) { try BackupDocument.decode(missingCategory.encoded()) }

        var selfPayment = document()
        selfPayment.trips[0].payments[0].toID = marko
        #expect(throws: BackupError.damaged) { try BackupDocument.decode(selfPayment.encoded()) }

        let truncated = try document().encoded().dropLast(20)
        #expect(throws: BackupError.self) { try BackupDocument.decode(Data(truncated)) }
    }

    @Test func safeFileNames() {
        #expect(BackupDocument.isSafeFileName("\(UUID().uuidString).jpg"))
        for bad in ["", ".hidden.jpg", "a/b.jpg", "../x.jpg", "a..jpg", String(repeating: "a", count: 101)] {
            #expect(!BackupDocument.isSafeFileName(bad), "\(bad)")
        }
    }
}

/// Automatic backups: Tally's cases with Delime's names, plus the background rule and receipt pruning.
@Suite struct AutoBackupTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = skopje
        return calendar
    }()

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func state(turnedOn: Date, lastSuccess: Date? = nil) -> AutoBackupState {
        var state = AutoBackupState(bookmark: Data([1]), folderName: "Delime", inCloud: true, turnedOnAt: turnedOn)
        state.lastSuccess = lastSuccess
        return state
    }

    func fails(_ state: inout AutoBackupState, at date: Date) -> Bool {
        state.recordFailure(at: date)
    }

    @Test func namesTheFileByTheLocalDay() {
        #expect(AutoBackupPolicy.fileName(for: date(2026, 11, 27, 9, 12), calendar: calendar) == "Delime Backup 2026-11-27.json")
        #expect(AutoBackupPolicy.fileName(for: date(2026, 11, 27, 0, 10), calendar: calendar) == "Delime Backup 2026-11-27.json")
        #expect(AutoBackupPolicy.fileName(for: date(2026, 11, 27, 23, 50), calendar: calendar) == "Delime Backup 2026-11-27.json")
    }

    @Test func readsTheDayOnlyFromAutomaticBackupNames() {
        #expect(AutoBackupPolicy.day(inFileName: "Delime Backup 2026-11-27.json") == "2026-11-27")
        #expect(AutoBackupPolicy.day(inFileName: ".Delime Backup 2026-11-27.json.icloud") == "2026-11-27")
        #expect(AutoBackupPolicy.fileName(forDay: "2026-11-27") == "Delime Backup 2026-11-27.json", "a placeholder's real name, to download it")
        for other in ["Delime backup 2026-11-27.json", "Delime Backup 2026-11-27 2.json", "Delime Backup 2026-11-27.json.tmp",
                      "Delime Backup 26-11-27.json", ".Delime Backup 2026-11-27.json", "Tally Backup 2026-11-27.json", "notes.txt", ""] {
            #expect(AutoBackupPolicy.day(inFileName: other) == nil, "\(other)")
        }
    }

    @Test func isDueTwentyHoursAfterTheLastBackup() {
        let last = date(2026, 11, 26, 9)
        #expect(state(turnedOn: last).isDue(now: last))
        let saved = state(turnedOn: last, lastSuccess: last)
        #expect(!saved.isDue(now: last.addingTimeInterval(20 * 3600 - 1)))
        #expect(saved.isDue(now: last.addingTimeInterval(20 * 3600)))
        #expect(saved.isDue(now: last.addingTimeInterval(-60)), "the clock moved back past it")
    }

    @Test func isDueOnBackgroundOnlyAfterAChange() {
        let saved = state(turnedOn: date(2026, 11, 1), lastSuccess: date(2026, 11, 27, 9))
        #expect(!saved.isDueOnBackground(lastChange: nil))
        #expect(!saved.isDueOnBackground(lastChange: date(2026, 11, 27, 8)))
        #expect(saved.isDueOnBackground(lastChange: date(2026, 11, 27, 10)))
        #expect(state(turnedOn: date(2026, 11, 1)).isDueOnBackground(lastChange: nil), "never saved")
    }

    @Test func warnsOnceAfterThreeDaysWithoutABackup() {
        var backup = state(turnedOn: date(2026, 11, 1), lastSuccess: date(2026, 11, 13, 9))
        #expect(!fails(&backup, at: date(2026, 11, 16, 8, 59)))
        #expect(fails(&backup, at: date(2026, 11, 16, 9)))
        #expect(!fails(&backup, at: date(2026, 11, 20)), "not again until a backup saves")
        backup.recordSuccess(at: date(2026, 11, 21))
        #expect(backup.lastFailure == nil && !backup.warned)
        #expect(!fails(&backup, at: date(2026, 11, 23)))
        #expect(fails(&backup, at: date(2026, 11, 24)))
    }

    @Test func countsFromTurningOnBeforeTheFirstBackup() {
        var backup = state(turnedOn: date(2026, 11, 10))
        #expect(!fails(&backup, at: date(2026, 11, 12)))
        #expect(fails(&backup, at: date(2026, 11, 13)))
    }

    @Test func stateSurvivesEncoding() throws {
        var backup = state(turnedOn: date(2026, 11, 10), lastSuccess: date(2026, 11, 15))
        _ = fails(&backup, at: date(2026, 11, 16))
        #expect(try JSONDecoder().decode(AutoBackupState.self, from: JSONEncoder().encode(backup)) == backup)
    }

    func files(from start: Date, through end: Date) -> [String] {
        var names: [String] = []
        var day = start
        while day <= end {
            names.append(AutoBackupPolicy.fileName(for: day, calendar: calendar))
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return names
    }

    func kept(_ names: [String]) -> Set<String> { Set(names).subtracting(AutoBackupPolicy.filesToDelete(names)) }

    @Test func keepsEverythingUpToFourteenDays() {
        #expect(AutoBackupPolicy.filesToDelete(files(from: date(2026, 11, 14), through: date(2026, 11, 27))).isEmpty)
        #expect(AutoBackupPolicy.filesToDelete([]).isEmpty)
    }

    @Test func keepsFourteenDaysAndTheFirstOfEachMonth() {
        let names = files(from: date(2026, 10, 8), through: date(2026, 11, 27))
        let expected = Set(files(from: date(2026, 11, 14), through: date(2026, 11, 27)))
            .union(["Delime Backup 2026-11-01.json", "Delime Backup 2026-10-08.json"])
        #expect(kept(names) == expected)
    }

    @Test func keepsTwelveMonthsAcrossTheYearBoundary() {
        let names = files(from: date(2025, 10, 1), through: date(2026, 11, 27))
        var expected = Set(files(from: date(2026, 11, 14), through: date(2026, 11, 27)))
        expected.insert("Delime Backup 2025-12-01.json")
        for month in 1...11 { expected.insert(AutoBackupPolicy.fileName(for: date(2026, month, 1), calendar: calendar)) }
        #expect(kept(names) == expected)
    }

    @Test func monthsWithoutBackupsDontCount() {
        let names = ["Delime Backup 2024-03-20.json", "Delime Backup 2024-03-21.json"] + files(from: date(2026, 11, 1), through: date(2026, 11, 27))
        let kept = kept(names)
        #expect(kept.contains("Delime Backup 2024-03-20.json"))
        #expect(!kept.contains("Delime Backup 2024-03-21.json"))
        #expect(kept.contains("Delime Backup 2026-11-01.json"))
        #expect(!kept.contains("Delime Backup 2026-11-02.json"))
    }

    @Test func neverDeletesOtherFiles() {
        let others = ["Delime backup 2026-01-02.json", "Delime Backup 2026-01-02 2.json", "notes.txt", "Delime Backup 2020-01-01.json.tmp"]
        let deleted = AutoBackupPolicy.filesToDelete(others + files(from: date(2025, 1, 1), through: date(2026, 11, 27)))
        #expect(!deleted.isEmpty)
        #expect(Set(deleted).isDisjoint(with: others))
    }

    @Test func prunesICloudPlaceholdersLikeFiles() {
        let names = files(from: date(2026, 10, 20), through: date(2026, 11, 27))
            + [".Delime Backup 2026-10-05.json.icloud", ".Delime Backup 2026-10-06.json.icloud"]
        let deleted = Set(AutoBackupPolicy.filesToDelete(names))
        #expect(!deleted.contains(".Delime Backup 2026-10-05.json.icloud"))
        #expect(deleted.contains(".Delime Backup 2026-10-06.json.icloud"))
    }

    @Test func receiptsGoOnlyWhenNoKeptBackupRefersToThem() {
        let kept = UUID(), gone = UUID(), placeholder = UUID()
        let present = ["\(kept.uuidString).jpg", "\(gone.uuidString).jpg", ".\(placeholder.uuidString).jpg.icloud", "notes.txt", "photo.jpg"]
        #expect(AutoBackupPolicy.receiptsToDelete(present: present, referenced: [kept])
                == ["\(gone.uuidString).jpg", ".\(placeholder.uuidString).jpg.icloud"])
        #expect(AutoBackupPolicy.receiptsToDelete(present: present, referenced: nil) == nil, "an unreadable kept backup keeps everything")
        #expect(AutoBackupPolicy.receiptFileName(kept) == "\(kept.uuidString).jpg")
    }
}
