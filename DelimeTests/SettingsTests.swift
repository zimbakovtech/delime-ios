import DelimeCore
import Foundation
import Testing
@testable import Delime

@MainActor @Suite(.serialized) struct SettingsTests {
    @Test func lockPolicy() {
        let now = Date.now
        #expect(!LockPolicy.shouldLock(mode: .off, coldLaunch: true, backgroundedAt: nil, now: now))
        #expect(LockPolicy.shouldLock(mode: .afterFiveMinutes, coldLaunch: true, backgroundedAt: nil, now: now), "a cold launch starts locked")
        #expect(!LockPolicy.shouldLock(mode: .afterFiveMinutes, coldLaunch: false, backgroundedAt: now - 299, now: now))
        #expect(LockPolicy.shouldLock(mode: .afterFiveMinutes, coldLaunch: false, backgroundedAt: now - 300, now: now))
        #expect(LockPolicy.shouldLock(mode: .onLaunch, coldLaunch: false, backgroundedAt: now - 1, now: now))
        #expect(!LockPolicy.shouldLock(mode: .onLaunch, coldLaunch: false, backgroundedAt: nil, now: now), "only inactive, e.g. Control Center")
    }

    @Test func changingTheHomeCurrencyAsksForRatesAgain() {
        let home = Settings.homeCurrency, rates = Settings.rates
        defer {
            Settings.homeCurrency = home
            Settings.rates = rates
        }
        Settings.changeHomeCurrency(to: "MKD")
        Settings.setRate(Decimal(57), for: "USD")
        #expect(Settings.rateTable.homeRate(of: "EUR") == Decimal(string: "61.5"), "EUR is prefilled while home is MKD")
        Settings.changeHomeCurrency(to: "eur")
        #expect(Settings.homeCurrency == "EUR")
        #expect(Settings.rateTable.homeRate(of: "USD") == nil, "typed against MKD, so gone")
        #expect(Settings.rateTable.homeRate(of: "EUR") == 1)
        #expect(Settings.rateTable.homeRate(of: "MKD") == nil, "no 61.5 default against a EUR home")
    }

    @Test func aSavedPurchaseKeepsItsRateWhenRatesChange() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        let purchase = try ledger.addPurchase(draft(Money(minorUnits: 615, currency: "MKD"), payers: [(ana, 615)], splits: [(ana, 615)],
                                                    rate: Decimal(string: "0.01626016260")), to: trip)
        let home = Settings.homeCurrency, rates = Settings.rates
        defer {
            Settings.homeCurrency = home
            Settings.rates = rates
        }
        Settings.changeHomeCurrency(to: "USD")
        #expect(purchase.rateToTrip == "0.0162601626")
        #expect(purchase.tripAmountMinor == 1000)
    }
}
