import DelimeCore
import SwiftUI

/// Any amount on screen, in monospaced digits. With `showsHome`, a trip-currency amount gets its
/// home-currency value beside it at today's typed rate ("€84.00 · 5.166 ден"), when the trip's
/// currency differs from home and "Show home currency" is on.
struct MoneyText: View {
    private let money: Money
    private let showsHome: Bool
    @Environment(\.locale) private var locale
    @AppStorage(Settings.Key.showHomeCurrency) private var showHomeCurrency = true
    @AppStorage(Settings.Key.homeCurrency) private var homeCurrency = CurrencyInfo.defaultHome

    init(_ money: Money, showsHome: Bool = false) {
        self.money = money
        self.showsHome = showsHome
    }

    var body: some View {
        if showsHome, let home = homeValue {
            // The home value reads as secondary, like the hero's line under the amount.
            Text("\(Text(money.formatted(locale: locale))) \(Text("· \(home.formatted(locale: locale))").foregroundStyle(.secondary))")
                .monospacedDigit()
        } else {
            Text(money.formatted(locale: locale)).monospacedDigit()
        }
    }

    private var homeValue: Money? {
        guard showHomeCurrency, money.currency != homeCurrency else { return nil }
        return Settings.rateTable.inHome(money)
    }
}

/// A balance in words and colour, never colour alone: "gets back €12.00", "owes €8.50", "settled".
/// Green and red are the palette's (≥ 4.5:1 on both backgrounds); system green is 2.2:1 on white.
struct BalanceText: View {
    let net: Money
    var showsHome = false

    var body: some View {
        Group {
            if net.minorUnits > 0 {
                Text("gets back \(Text(MoneyText.string(net)))").foregroundStyle(CategoryPalette.fill(4))
            } else if net.minorUnits < 0 {
                Text("owes \(Text(MoneyText.string(-net)))").foregroundStyle(CategoryPalette.fill(0))
            } else {
                Text("settled").foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
    }
}

extension MoneyText {
    /// The formatted string, for text that embeds an amount.
    nonisolated static func string(_ money: Money, locale: Locale = .current) -> String {
        money.formatted(locale: locale)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.s) {
        MoneyText(Money(minorUnits: 8400, currency: "EUR"), showsHome: true)
        MoneyText(Money(minorUnits: 1230, currency: "MKD"))
        BalanceText(net: Money(minorUnits: 1200, currency: "EUR"))
        BalanceText(net: Money(minorUnits: -850, currency: "EUR"))
        BalanceText(net: Money(minorUnits: 0, currency: "EUR"))
    }
}
