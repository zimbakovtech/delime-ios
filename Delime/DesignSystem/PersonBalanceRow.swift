import DelimeCore
import SwiftUI

/// A person's paid, share, what they paid back or received, and the balance in words. The parts add up
/// to the balance, so it can be checked by eye (Settle up and the import preview use the same row).
struct PersonBalanceRow: View {
    let name: String
    /// The avatar's colour, when the person exists in Delime.
    var colorIndex: Int?
    var isNew = false
    let balance: Balance
    let currency: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            if let colorIndex, !typeSize.isAccessibilitySize { PersonAvatar(name: name, colorIndex: colorIndex) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.s) {
                    Text(name)
                    if isNew { Text("New").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                BalanceText(net: money(balance.net))
                    .font(.subheadline.weight(.semibold))
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String { BalanceWords.details(balance, currency: currency) }

    private func money(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: currency) }
}

/// A balance as plain text, for rows and for the summaries shared to the group chat.
enum BalanceWords {
    /// "Paid 515,50 € · share 237,11 € · received 278,39 €": the parts that add up to the balance.
    static func details(_ balance: Balance, currency: String, locale: Locale = .current) -> String {
        func string(_ minor: Int64) -> String { MoneyText.string(Money(minorUnits: minor, currency: currency), locale: locale) }
        var parts = [String(localized: "Paid \(string(balance.paid))"), String(localized: "share \(string(balance.share))")]
        if balance.settled > 0 { parts.append(String(localized: "paid back \(string(balance.settled))")) }
        if balance.settled < 0 { parts.append(String(localized: "received \(string(-balance.settled))")) }
        return parts.joined(separator: " · ")
    }

    /// The balance worked out: "Paid 210,00 € − share 229,43 € − received 20,00 € = owes 39,43 €".
    static func sum(_ balance: Balance, currency: String, locale: Locale = .current) -> String {
        func string(_ minor: Int64) -> String { MoneyText.string(Money(minorUnits: minor, currency: currency), locale: locale) }
        var text = String(localized: "Paid \(string(balance.paid)) − share \(string(balance.share))")
        if balance.settled > 0 { text += " " + String(localized: "+ paid back \(string(balance.settled))") }
        if balance.settled < 0 { text += " " + String(localized: "− received \(string(-balance.settled))") }
        return text + " = " + net(balance.net, currency: currency, locale: locale)
    }

    /// "gets back 274,39 €", "owes 39,43 €" or "settled".
    static func net(_ net: Int64, currency: String, locale: Locale = .current) -> String {
        let amount = MoneyText.string(Money(minorUnits: abs(net), currency: currency), locale: locale)
        if net > 0 { return String(localized: "gets back \(amount)") }
        if net < 0 { return String(localized: "owes \(amount)") }
        return String(localized: "settled")
    }
}
