import Foundation

/// Automatic backups (SPEC §5.8, Tally's §5.28 rules): when one is due, file names, which old files go.
public enum AutoBackupPolicy {
    /// A backup is due on activation 20 hours after the last one.
    public static let interval: TimeInterval = 20 * 60 * 60
    /// "Backup didn't save" waits this long without a saved backup.
    public static let warnAfter: TimeInterval = 3 * 24 * 60 * 60
    public static let keptDays = 14
    public static let keptMonths = 12
    /// The folder beside the JSON files that holds receipt photos.
    public static let receiptsFolder = "Receipts"

    /// "Delime Backup 2026-11-27.json", the day in `calendar`'s time zone: a second backup that day replaces the first.
    public static func fileName(for date: Date, calendar: Calendar) -> String {
        fileName(forDay: date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()))
    }

    /// "Delime Backup 2026-11-27.json" for the day "2026-11-27".
    public static func fileName(forDay day: String) -> String {
        "Delime Backup \(day).json"
    }

    /// The day ("2026-11-27") in an automatic backup's file name, also in iCloud Drive's placeholder for a file
    /// that isn't downloaded (".Delime Backup 2026-11-27.json.icloud"); nil for any other name.
    public static func day(inFileName name: String) -> String? {
        var name = Substring(name)
        if name.hasPrefix("."), name.hasSuffix(".icloud") { name = name.dropFirst().dropLast(".icloud".count) }
        return name.wholeMatch(of: /Delime Backup ([0-9]{4}-[0-9]{2}-[0-9]{2})\.json/).map { String($0.1) }
    }

    /// Automatic backups to delete: all but the 14 newest days and the earliest file of each of the 12 newest
    /// months that have one. Names that aren't automatic backups are never returned.
    public static func filesToDelete(_ names: [String]) -> [String] {
        let dated = names.compactMap { name in day(inFileName: name).map { (name: name, day: $0) } }
        let days = Set(dated.map(\.day)).sorted(by: >)
        var kept = Set(days.prefix(keptDays))
        let months = Dictionary(grouping: days) { $0.prefix(7) }
        for (_, monthDays) in months.sorted(by: { $0.key > $1.key }).prefix(keptMonths) {
            if let earliest = monthDays.min() { kept.insert(earliest) }
        }
        return dated.filter { !kept.contains($0.day) }.map(\.name)
    }

    /// A receipt photo's file name in the Receipts folder.
    public static func receiptFileName(_ id: UUID) -> String {
        "\(id.uuidString).jpg"
    }

    /// Receipt photos in the Receipts folder that no kept backup refers to. Only `<uuid>.jpg` names
    /// (and their iCloud placeholders) are ever returned; nil when a kept backup couldn't be read,
    /// since its references are unknown and nothing may go.
    public static func receiptsToDelete(present: [String], referenced: Set<UUID>?) -> [String]? {
        guard let referenced else { return nil }
        return present.filter { name in
            var base = Substring(name)
            if base.hasPrefix("."), base.hasSuffix(".icloud") { base = base.dropFirst().dropLast(".icloud".count) }
            guard base.hasSuffix(".jpg"), let id = UUID(uuidString: String(base.dropLast(4))) else { return false }
            return !referenced.contains(id)
        }
    }
}

/// The chosen folder and how the automatic backups went. Kept in the app's defaults and never in a backup:
/// a folder bookmark only works on the phone that made it.
public struct AutoBackupState: Codable, Sendable, Equatable {
    /// The folder's security-scoped bookmark.
    public var bookmark: Data
    public var folderName: String
    public var inCloud: Bool
    public var turnedOnAt: Date
    public var lastSuccess: Date?
    /// The newest failed attempt since the last saved backup.
    public var lastFailure: Date?
    /// "Backup didn't save" went out; not again until a backup saves.
    public var warned = false

    public init(bookmark: Data, folderName: String, inCloud: Bool, turnedOnAt: Date) {
        self.bookmark = bookmark
        self.folderName = folderName
        self.inCloud = inCloud
        self.turnedOnAt = turnedOnAt
    }

    /// At once before the first backup, then 20 hours after the last one (or when the clock moved back past it).
    public func isDue(now: Date) -> Bool {
        guard let lastSuccess else { return true }
        return now < lastSuccess || now.timeIntervalSince(lastSuccess) >= AutoBackupPolicy.interval
    }

    /// Going to the background: due when anything changed since the last saved backup (or there is none).
    public func isDueOnBackground(lastChange: Date?) -> Bool {
        guard let lastSuccess else { return true }
        guard let lastChange else { return false }
        return lastChange > lastSuccess
    }

    public mutating func recordSuccess(at now: Date) {
        lastSuccess = now
        lastFailure = nil
        warned = false
    }

    /// True when this failure should post "Backup didn't save": nothing has saved for 3 days since the last
    /// backup (or since it was turned on), and it hasn't been posted since.
    public mutating func recordFailure(at now: Date) -> Bool {
        lastFailure = now
        guard !warned, now.timeIntervalSince(lastSuccess ?? turnedOnAt) >= AutoBackupPolicy.warnAfter else { return false }
        warned = true
        return true
    }
}
