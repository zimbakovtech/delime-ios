import DelimeCore
import Foundation

/// Preferences in the app's own `UserDefaults`. Views observe them with `@AppStorage(Settings.Key.x)`.
enum Settings {
    enum Key {
        static let homeCurrency = "homeCurrency"
        static let showHomeCurrency = "showHomeCurrency"
        static let rates = "rates"
        static let lockMode = "lockMode"
        static let lastTripCurrency = "lastTripCurrency"
        static let recentCurrencies = "recentCurrencies"
        static let lastChangeAt = "lastChangeAt"
        static let autoBackup = "autoBackup"
    }

    enum LockMode: String, CaseIterable, Sendable {
        case off, onLaunch, afterFiveMinutes
    }

    static var defaults: UserDefaults { .standard }

    static func registerDefaults() {
        defaults.register(defaults: [
            Key.homeCurrency: CurrencyInfo.defaultHome,
            Key.showHomeCurrency: true,
            Key.lockMode: LockMode.afterFiveMinutes.rawValue,
        ])
    }

    static var homeCurrency: String {
        get { defaults.string(forKey: Key.homeCurrency) ?? CurrencyInfo.defaultHome }
        set { defaults.set(newValue, forKey: Key.homeCurrency) }
    }

    static var showHomeCurrency: Bool {
        get { defaults.object(forKey: Key.showHomeCurrency) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.showHomeCurrency) }
    }

    /// "1 <code> = x <home>" as canonical decimal strings. EUR is 61.5 until typed, while home is MKD.
    static var rates: [String: String] {
        get {
            var stored = defaults.dictionary(forKey: Key.rates) as? [String: String] ?? [:]
            if stored["EUR"] == nil, homeCurrency == "MKD" {
                stored["EUR"] = CurrencyConverter.rateString(CurrencyInfo.defaultEURRate)
            }
            return stored
        }
        set { defaults.set(newValue, forKey: Key.rates) }
    }

    static var rateTable: RateTable {
        RateTable(home: homeCurrency, rates: rates.compactMapValues(CurrencyConverter.rate(from:)))
    }

    static func setRate(_ rate: Decimal, for code: String) {
        var all = rates
        all[code.uppercased()] = CurrencyConverter.rateString(rate)
        rates = all
    }

    /// Rates are typed against home, so they're entered again after a change; saved purchases keep
    /// their locked rates.
    static func changeHomeCurrency(to code: String) {
        homeCurrency = code.uppercased()
        rates = [:]
    }

    /// While home is MKD, EUR falls back to 61.5 again.
    static func removeRate(for code: String) {
        var stored = defaults.dictionary(forKey: Key.rates) as? [String: String] ?? [:]
        stored[code.uppercased()] = nil
        defaults.set(stored, forKey: Key.rates)
    }

    static var lockMode: LockMode {
        get { defaults.string(forKey: Key.lockMode).flatMap(LockMode.init(rawValue:)) ?? .afterFiveMinutes }
        set { defaults.set(newValue.rawValue, forKey: Key.lockMode) }
    }

    /// A new trip's currency: the last one used for a trip, EUR at first.
    static var lastTripCurrency: String {
        get { defaults.string(forKey: Key.lastTripCurrency) ?? "EUR" }
        set { defaults.set(newValue, forKey: Key.lastTripCurrency) }
    }

    /// Purchase currencies used lately, newest first; at most 5.
    static var recentCurrencies: [String] {
        get { defaults.stringArray(forKey: Key.recentCurrencies) ?? [] }
        set { defaults.set(Array(newValue.prefix(5)), forKey: Key.recentCurrencies) }
    }

    static func noteCurrencyUsed(_ code: String) {
        recentCurrencies = [code] + recentCurrencies.filter { $0 != code }
    }

    /// When the store last changed, so a background backup runs only after a change (DECISIONS #13).
    static var lastChangeAt: Date? {
        get { defaults.object(forKey: Key.lastChangeAt) as? Date }
        set { defaults.set(newValue, forKey: Key.lastChangeAt) }
    }

    /// Automatic backup's folder and history; nil while it's off. Never in a backup.
    static var autoBackup: AutoBackupState? {
        get { defaults.data(forKey: Key.autoBackup).flatMap { try? JSONDecoder().decode(AutoBackupState.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.autoBackup) }
    }

    /// "Delete all data": typed rates, recents and automatic backup go; preferences stay.
    static func resetData() {
        for key in [Key.rates, Key.recentCurrencies, Key.lastTripCurrency, Key.autoBackup, Key.lastChangeAt] {
            defaults.removeObject(forKey: key)
        }
    }
}
