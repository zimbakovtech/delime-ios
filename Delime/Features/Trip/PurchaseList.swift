import DelimeCore
import SwiftUI

/// A trip's purchases, newest first, grouped by day with day totals (SPEC §5.4).
struct PurchaseDay: Identifiable {
    let day: Date
    let purchases: [Purchase]
    var id: Date { day }

    static func groups(_ purchases: [Purchase], calendar: Calendar = .current) -> [PurchaseDay] {
        Dictionary(grouping: purchases) { calendar.startOfDay(for: $0.date) }
            .map { PurchaseDay(day: $0.key, purchases: $0.value.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }) }
            .sorted { $0.day > $1.day }
    }

    func total(currency: String) -> Money {
        Money(minorUnits: purchases.reduce(0) { $0 + $1.tripAmountMinor }, currency: currency)
    }
}

extension Purchase {
    /// Search covers name, note, category and people.
    func matches(_ query: String, in trip: Trip) -> Bool {
        let query = query.trimmed
        guard !query.isEmpty else { return true }
        let people = personIDs.compactMap { trip.person($0)?.name }
        return ([name, note, category?.name ?? ""] + people).contains { $0.localizedStandardContains(query) }
    }

    /// "Ana paid", "Ana and 2 others paid".
    func paidByText(in trip: Trip) -> String {
        let names = payers.compactMap { trip.person($0.personID)?.name }
        guard let first = names.first else { return "" }
        if names.count == 1 { return String(localized: "\(first) paid") }
        return inflected("\(first) and ^[\(names.count - 1) other](inflect: true) paid")
    }

    /// Who shares it when it isn't everyone on the trip: "not Eva", "for Ana and Eva", "for 3 of 5".
    /// Nil when everyone shares it, the usual case.
    func splitText(in trip: Trip) -> String? {
        let ids = Set(splits.map(\.personID))
        let people = trip.sortedPeople
        guard !ids.isEmpty, people.contains(where: { !ids.contains($0.id) }) else { return nil }
        let inSplit = people.filter { ids.contains($0.id) }
        let left = people.filter { !ids.contains($0.id) }
        if left.count == 1, people.count > 2 { return String(localized: "not \(left[0].name)") }
        if inSplit.count <= 2 { return String(localized: "for \(inSplit.map(\.name).formatted(.list(type: .and)))") }
        return String(localized: "for \(inSplit.count) of \(people.count)")
    }
}

struct DayHeader: View {
    let day: Date
    let total: Money
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            Text(title)
            if !typeSize.isAccessibilitySize { Spacer() }
            MoneyText(total).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        let sameYear = calendar.isDate(day, equalTo: .now, toGranularity: .year)
        return day.formatted(sameYear ? .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                                      : .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}

struct PurchaseRow: View {
    let purchase: Purchase
    let trip: Trip
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: Spacing.m) {
            CategoryBadge(symbol: purchase.category?.symbol ?? BuiltInCategory.other.symbol,
                          colorIndex: purchase.category?.colorIndex ?? BuiltInCategory.other.colorIndex)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    amounts(alignment: .leading)
                    subtitle
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    title
                    subtitle
                }
                Spacer(minLength: Spacing.s)
                amounts(alignment: .trailing)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(purchase.displayName)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
    }

    private var subtitle: some View {
        HStack(spacing: Spacing.xs) {
            Text([purchase.paidByText(in: trip), purchase.splitText(in: trip)].compactMap { $0 }.joined(separator: " · "))
            if !purchase.receipts.isEmpty {
                Image(systemName: "doc.text.image")
                    .accessibilityLabel(Text("Has receipt photos"))
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    private func amounts(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            MoneyText(purchase.amount)
            if purchase.isConverted {
                MoneyText(purchase.tripAmount)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
