import DelimeCore
import SwiftData
import SwiftUI

/// One person on a trip, from Settle up and People: the balance and its sum, every purchase they
/// paid, their share of every purchase they're in, and their payments. It answers a friend's
/// "why do I owe this?" on one screen, and Share sends the same breakdown to them.
struct PersonView: View {
    let tripID: UUID
    let personID: UUID
    @Query private var trips: [Trip]

    init(tripID: UUID, personID: UUID) {
        self.tripID = tripID
        self.personID = personID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
    }

    var body: some View {
        if let trip = trips.first, let person = trip.person(personID) {
            PersonBreakdown(trip: trip, person: person)
        } else {
            ContentUnavailableView("This person was deleted", systemImage: "person")
        }
    }
}

private struct PersonBreakdown: View {
    let trip: Trip
    let person: Person
    @Environment(Router.self) private var router
    @State private var editing = false

    var body: some View {
        let balance = trip.balance(of: person.id)
        let parts = trip.parts(of: person.id)
        let payments = trip.payments(of: person.id)
        List {
            Section {
                HStack(spacing: Spacing.m) {
                    PersonAvatar(person)
                    VStack(alignment: .leading, spacing: 2) {
                        BalanceText(net: money(balance.net))
                            .font(.title3.weight(.semibold))
                        HomeValueText(money: money(abs(balance.net)))
                    }
                }
                .padding(.vertical, Spacing.xs)
                .accessibilityElement(children: .combine)
            } footer: {
                Text(BalanceWords.sum(balance, currency: trip.currencyCode)).monospacedDigit()
            }
            if !parts.paid.isEmpty {
                Section {
                    ForEach(parts.paid) { PartRow(part: $0, trip: trip) }
                } header: {
                    TotalHeader(title: String(localized: "Paid"), total: money(balance.paid))
                }
            }
            if !parts.shares.isEmpty {
                Section {
                    ForEach(parts.shares) { PartRow(part: $0, trip: trip) }
                } header: {
                    TotalHeader(title: String(localized: "Share"), total: money(balance.share))
                }
            }
            if !payments.isEmpty {
                Section("Payments") {
                    ForEach(payments) { PaymentRow(payment: $0, currency: trip.currencyCode) }
                }
            }
            if parts.paid.isEmpty, parts.shares.isEmpty, payments.isEmpty {
                ContentUnavailableView {
                    Label("No purchases yet", systemImage: "cart")
                } description: {
                    Text("Purchases \(person.name) paid or shares appear here.")
                }
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(person.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: ShareText.person(person, in: trip),
                          preview: SharePreview(Text("\(person.name) · \(trip.name)"))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button("Edit") { editing = true }
                    .accessibilityHint(Text("Rename or change colour"))
            }
        }
        .sheet(isPresented: $editing) { PersonEditorSheet(person: person) }
    }

    private func money(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: trip.currencyCode) }
}

/// "Paid" or "Share" with the section's total, so the parts can be added up by eye.
private struct TotalHeader: View {
    let title: String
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
}

/// A purchase with this person's part of it; opens the purchase.
private struct PartRow: View {
    let part: PersonPart
    let trip: Trip
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let purchase = part.purchase
        Button {
            router.sheet = .purchase(trip: trip.id, purchase: purchase.id)
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: Spacing.m))
            layout {
                if !typeSize.isAccessibilitySize {
                    CategoryBadge(symbol: purchase.category?.symbol ?? BuiltInCategory.other.symbol,
                                  colorIndex: purchase.category?.colorIndex ?? BuiltInCategory.other.colorIndex)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(purchase.displayName).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text("\(purchase.date.formatted(.dateTime.day().month(.abbreviated))) · total \(Text(MoneyText.string(purchase.tripAmount)).monospacedDigit())")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                MoneyText(Money(minorUnits: part.amountMinor, currency: trip.currencyCode))
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonView(tripID: PreviewData.trip?.id ?? UUID(), personID: PreviewData.trip?.sortedPeople.first?.id ?? UUID())
    }
    .modelContainer(PreviewData.container)
    .environment(Router.shared)
}
#endif
