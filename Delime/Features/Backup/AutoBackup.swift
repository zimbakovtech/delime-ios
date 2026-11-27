import DelimeCore
import Foundation
import OSLog
import SwiftData
import UIKit
import UserNotifications

/// Automatic backups (SPEC §5.8, Tally §5.28): the backup JSON (without photos) goes into a folder the
/// owner picked, with the photos in a Receipts folder beside it, and old backups are pruned. The store
/// is read on the main context; the files are written off the main thread.
@MainActor
enum AutoBackup {
    /// What a run did, for Settings: the success haptic, or why nothing new saved.
    enum Outcome { case saved, alreadyThere, notSaved }

    private static var running = false
    /// Off in tests, so a test run doesn't leave the system's permission prompt pending.
    static var asksForNotifications = true

    /// On activation: a backup once the last saved one is 20 hours old.
    static func runIfDue(now: Date = .now) async {
        guard Settings.autoBackup?.isDue(now: now) == true else { return }
        await backUp(ledger: Ledger(context: DelimeContainer.shared.mainContext), now: now)
    }

    /// Going to the background: when anything changed since the last saved backup, inside a background
    /// task so the write finishes after the app leaves the screen. Replaces that day's file.
    static func runOnBackground(now: Date = .now) {
        guard Settings.autoBackup?.isDueOnBackground(lastChange: Settings.lastChangeAt) == true else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Backup") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        Task {
            await backUp(ledger: Ledger(context: DelimeContainer.shared.mainContext), now: now)
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    /// Turns automatic backup on with a folder just picked (or switches folders), then backs up at once.
    @discardableResult
    static func turnOn(folder url: URL, ledger: Ledger, now: Date = .now) async throws -> Outcome {
        let folder = try await BackupFolder.info(forPicked: url)
        let previous = Settings.autoBackup
        var state = AutoBackupState(bookmark: folder.bookmark, folderName: folder.name, inCloud: folder.inCloud, turnedOnAt: now)
        // The same folder picked again (the failure row asks for it) is still this setup (Tally #270).
        if let previous, previous.folderName == folder.name, previous.inCloud == folder.inCloud {
            state.lastSuccess = previous.lastSuccess
            state.warned = previous.warned
        }
        Settings.autoBackup = state
        if asksForNotifications { BackupNotifications.requestPermission() }
        return await backUp(ledger: ledger, now: now)
    }

    /// Saves today's backup and records how it went. Nothing is saved while there are no trips or from
    /// the stand-in store after the real one failed to open, and today's file is replaced only by the
    /// setup that saved it (Tally #241, #248, #249); after 3 days without one, "Backup didn't save" goes out once.
    @discardableResult
    static func backUp(ledger: Ledger, now: Date = .now, calendar: Calendar = .current) async -> Outcome {
        guard var state = Settings.autoBackup, !running, !DelimeContainer.loadFailed else { return .notSaved }
        running = true
        // Any run (on activation, Back up now) finishes if the app leaves the screen meanwhile.
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Backup") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        defer {
            running = false
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
        let bookmark = state.bookmark
        var warn = false
        do {
            guard ledger.hasTrips else { return .notSaved }
            let folder = try await BackupFolder.resolve(bookmark)
            let fileName = AutoBackupPolicy.fileName(for: now, calendar: calendar)
            let replacing = state.lastSuccess.map { calendar.isDate($0, inSameDayAs: now) } ?? false
            if !replacing, try await BackupFolder.hasFile(forDayOf: fileName, in: folder.url) { return .alreadyThere }
            let backup = try ledger.makeBackup(now: now, embedImages: false)
            let receipts = backup.trips.flatMap(\.purchases).flatMap(\.receipts).map { (id: $0.id, fileName: $0.fileName) }
            guard let saved = try await BackupFolder.save(
                backup, receipts: receipts, as: fileName, in: folder.url, from: bookmark, stale: folder.stale, replacing: replacing
            ) else { return .alreadyThere }
            state.bookmark = saved.bookmark
            state.folderName = saved.name
            state.inCloud = saved.inCloud
            state.recordSuccess(at: now)
            BackupNotifications.clear()
        } catch {
            Logger.backup.error("Automatic backup failed: \(error.localizedDescription, privacy: .public)")
            warn = state.recordFailure(at: now)
        }
        // Turned off or moved to another folder meanwhile: that choice stands, and no warning goes out.
        guard Settings.autoBackup?.bookmark == bookmark else { return .notSaved }
        Settings.autoBackup = state
        if warn { BackupNotifications.postFailure() }
        return state.lastFailure == nil ? .saved : .notSaved
    }
}

/// The file side of automatic backups, off the main thread: the folder through its security-scoped
/// bookmark, coordinated atomic writes, receipt photos written once, and pruning.
enum BackupFolder {
    struct Info: Sendable {
        var bookmark: Data
        var name: String
        var inCloud: Bool
    }

    @concurrent
    static func info(forPicked folder: URL) async throws -> Info {
        try accessing(folder) { info(of: folder, bookmark: try folder.bookmarkData()) }
    }

    @concurrent
    static func resolve(_ bookmark: Data) async throws -> (url: URL, stale: Bool) {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        // A bookmark follows its folder into Recently Deleted, which empties itself after 30 days.
        guard !folder.path(percentEncoded: false).contains("/.Trash/") else { throw CocoaError(.fileNoSuchFile) }
        return (folder, stale)
    }

    @concurrent
    static func hasFile(forDayOf fileName: String, in folder: URL) async throws -> Bool {
        try accessing(folder) { try holdsDay(of: fileName, in: folder) }
    }

    /// Writes the photos not in Receipts yet, then `backup` as `fileName`, then prunes old backups and
    /// the photos no kept backup refers to. A file for that day is replaced only when `replacing`;
    /// otherwise nil comes back. Nothing is deleted unless the new backup wrote.
    @concurrent
    static func save(_ backup: BackupDocument, receipts: [(id: UUID, fileName: String)], as fileName: String, in folder: URL,
                     from bookmark: Data, stale: Bool, replacing: Bool) async throws -> Info? {
        let data = try backup.encoded()
        let source = ReceiptStore.directory
        return try accessing(folder) {
            if !replacing, try holdsDay(of: fileName, in: folder) { return nil }
            let photos = folder.appending(path: AutoBackupPolicy.receiptsFolder, directoryHint: .isDirectory)
            if !receipts.isEmpty { try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true) }
            let present = Set((try? FileManager.default.contentsOfDirectory(atPath: photos.path(percentEncoded: false))) ?? [])
            for receipt in receipts {
                let name = AutoBackupPolicy.receiptFileName(receipt.id)
                // Written once, never rewritten; an iCloud placeholder counts as there.
                guard !present.contains(name), !present.contains(".\(name).icloud"),
                      let jpeg = try? Data(contentsOf: source.appending(path: receipt.fileName)) else { continue }
                try write(jpeg, to: photos.appending(path: name))
            }
            try write(data, to: folder.appending(path: fileName))
            prune(folder, keeping: fileName)
            return info(of: folder, bookmark: stale ? try folder.bookmarkData() : bookmark)
        }
    }

    /// The backup in a folder the owner picked to restore from: its newest automatic backup, with
    /// photos read from its Receipts folder. On a new iPhone the files may still be iCloud
    /// placeholders; reading them coordinated downloads them.
    @concurrent
    static func newestBackup(in folder: URL) async throws -> (document: BackupDocument, images: [UUID: Data]) {
        try accessing(folder) {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            guard let day = names.compactMap(AutoBackupPolicy.day(inFileName:)).max() else { throw BackupError.notDelimeBackup }
            let document = try BackupDocument.decode(read(folder.appending(path: AutoBackupPolicy.fileName(forDay: day))))
            return (document, images(for: document, in: folder))
        }
    }

    /// Photos for a backup from a folder's Receipts folder: the one beside a picked file (readable
    /// only when iOS allows it), or a folder the owner chose for them.
    @concurrent
    static func images(for document: BackupDocument, inFolder folder: URL) async -> [UUID: Data] {
        accessing(folder) { images(for: document, in: folder) }
    }

    private static func images(for document: BackupDocument, in folder: URL) -> [UUID: Data] {
        let photos = folder.appending(path: AutoBackupPolicy.receiptsFolder, directoryHint: .isDirectory)
        var found: [UUID: Data] = [:]
        for receipt in document.trips.flatMap(\.purchases).flatMap(\.receipts) where receipt.imageData == nil {
            if let data = try? read(photos.appending(path: AutoBackupPolicy.receiptFileName(receipt.id))) {
                found[receipt.id] = data
            }
        }
        return found
    }

    /// Coordinated, so an iCloud file that isn't on this iPhone yet is downloaded first.
    private static func read(_ file: URL) throws -> Data {
        var coordination: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordination) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordination { throw coordination }
        return try result.get()
    }

    private static func holdsDay(of fileName: String, in folder: URL) throws -> Bool {
        let day = AutoBackupPolicy.day(inFileName: fileName)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        return names.contains { AutoBackupPolicy.day(inFileName: $0) == day }
    }

    private static func accessing<T>(_ folder: URL, _ work: () throws -> T) rethrows -> T {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try work()
    }

    /// Atomic and coordinated: the old file stays whole until the new one is complete.
    private static func write(_ data: Data, to file: URL) throws {
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
    }

    /// Deletes only automatic backups past keeping, never the one just written, then photos no kept
    /// backup refers to (none when a kept backup can't be read; DECISIONS #14). The new backup is
    /// already saved, so failures here are only logged.
    private static func prune(_ folder: URL, keeping fileName: String) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) else {
            return Logger.backup.error("Backup folder unreadable")
        }
        let doomed = Set(AutoBackupPolicy.filesToDelete(names)).subtracting([fileName])
        for name in doomed { delete(folder.appending(path: name)) }

        var referenced: Set<UUID>? = []
        for name in names where AutoBackupPolicy.day(inFileName: name) != nil && !doomed.contains(name) {
            guard !name.hasPrefix("."), let data = try? Data(contentsOf: folder.appending(path: name)),
                  let ids = try? JSONDecoder().decode(ReceiptIDs.self, from: data) else {
                referenced = nil
                break
            }
            referenced?.formUnion(ids.trips.flatMap(\.purchases).flatMap(\.receipts).map(\.id))
        }
        let photos = folder.appending(path: AutoBackupPolicy.receiptsFolder, directoryHint: .isDirectory)
        let present = (try? FileManager.default.contentsOfDirectory(atPath: photos.path(percentEncoded: false))) ?? []
        for name in AutoBackupPolicy.receiptsToDelete(present: present, referenced: referenced) ?? [] {
            delete(photos.appending(path: name))
        }
    }

    /// Only what pruning needs from a kept backup, without decoding and checking all of it each run.
    private struct ReceiptIDs: Decodable {
        struct Trip: Decodable { let purchases: [Purchase] }
        struct Purchase: Decodable { let receipts: [Receipt] }
        struct Receipt: Decodable { let id: UUID }
        let trips: [Trip]
    }

    private static func delete(_ file: URL) {
        var coordination: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forDeleting, error: &coordination) { url in
            do { try FileManager.default.removeItem(at: url) } catch {
                Logger.backup.error("Old backup file not deleted: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func info(of folder: URL, bookmark: Data) -> Info {
        let values = try? folder.resourceValues(forKeys: [.localizedNameKey, .isUbiquitousItemKey])
        return Info(
            bookmark: bookmark, name: values?.localizedName ?? folder.lastPathComponent,
            inCloud: values?.isUbiquitousItem == true || folder.path(percentEncoded: false).contains("/Mobile Documents/")
        )
    }
}

/// "Backup didn't save": the app's only notification, once, after 3 days of failed automatic backups.
/// A tap opens Backup and data.
enum BackupNotifications {
    static let identifier = "backup.failed"

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func postFailure() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Backup didn’t save")
        content.body = String(localized: "Open Delime to choose the backup folder again.")
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    static func clear() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}

/// Opens Backup and data when the warning is tapped. The completion-handler form, finished on the
/// main thread (Tally #186: the async form crashed when it finished off the main thread).
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationHandler()

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { Router.shared.open(.backup) }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
