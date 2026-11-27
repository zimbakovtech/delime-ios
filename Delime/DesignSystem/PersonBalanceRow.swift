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

    /// "Paid 515,50 € · share 237,11 € · received 278,39 €".
    private var details: String {
        var parts = [String(localized: "Paid \(MoneyText.string(money(balance.paid)))"),
                     String(localized: "share \(MoneyText.string(money(balance.share)))")]
        if balance.settled > 0 { parts.append(String(localized: "paid back \(MoneyText.string(money(balance.settled)))")) }
        if balance.settled < 0 { parts.append(String(localized: "received \(MoneyText.string(money(-balance.settled)))")) }
        return parts.joined(separator: " · ")
    }

    private func money(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: currency) }
}
