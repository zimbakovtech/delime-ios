import DelimeCore
import SwiftData
import SwiftUI

/// Settle up (SPEC §5.5): balances in words, the plan with "Simplify debts", Mark as paid, History.
struct SettleUpView: View {
    let tripID: UUID
    @Query private var trips: [Trip]

    init(tripID: UUID) {
        self.tripID = tripID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
    }

    var body: some View {
        if let trip = trips.first {
            SettleUpList(trip: trip)
        } else {
            ContentUnavailableView("This trip was deleted", systemImage: "suitcase")
        }
    }
}

struct PlannedPayment: Identifiable, Hashable {
    let from: UUID
    let to: UUID
    let amountMinor: Int64
    var id: String { "\(from)-\(to)-\(amountMinor)" }
}

private struct SettleUpList: View {
    let trip: Trip
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @State private var paying: PlannedPayment?
    @State private var saveFailed = false
    @State private var deletions = 0

    var body: some View {
        let plan = trip.plan
        ScrollViewReader { proxy in
        List {
            if plan.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Label("Everyone is settled", systemImage: "checkmark.circle.fill")
                            .font(.title3.weight(.semibold))
                        AmountWithHome(money: trip.total, suffix: String(localized: "spent"))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, Spacing.xs)
                    .accessibilityElement(children: .combine)
                }
            } else {
                Section("Who pays whom") {
                    ForEach(plan, id: \.self) { transfer in
                        PlanRow(trip: trip, transfer: transfer) {
                            paying = PlannedPayment(from: transfer.from, to: transfer.to, amountMinor: transfer.amountMinor)
                        }
                    }
                }
                Section {
                    Toggle("Simplify debts", isOn: simplify)
                } footer: {
                    Text(trip.simplifyDebts
                         ? "The fewest payments that settle everyone. Turn off to pay each person back directly."
                         : "Each person pays back the people they owe, netted only between the two.")
                }
            }
            Section("Balances") {
                ForEach(Array(zip(trip.sortedPeople, trip.balances)), id: \.0.id) { person, balance in
                    BalanceRow(person: person, balance: balance, currency: trip.currencyCode)
                }
            }
            if !trip.payments.isEmpty {
                Section {
                    ForEach(trip.payments.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }) { payment in
                        PaymentRow(payment: payment, currency: trip.currencyCode)
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { delete(payment) }
                            }
                    }
                } header: {
                    Text("History").id("history")
                }
            }
        }
        .onAppear {
            #if DEBUG
            if DebugLaunch.route == "history" { proxy.scrollTo("history", anchor: .top) }
            #endif
        }
        }
        .navigationTitle("Settle up")
        .sheet(item: $paying) { MarkPaidSheet(trip: trip, planned: $0) }
        .saveErrorAlert(isPresented: $saveFailed)
        .sensoryFeedback(.impact(weight: .light), trigger: deletions)
        .onAppear {
            #if DEBUG
            if DebugLaunch.route == "markPaid", let first = plan.first {
                paying = PlannedPayment(from: first.from, to: first.to, amountMinor: first.amountMinor)
            }
            #endif
        }
    }

    private var simplify: Binding<Bool> {
        Binding(get: { trip.simplifyDebts }, set: { on in
            do { try Ledger(context: context).setSimplifyDebts(trip, on) } catch { saveFailed = true }
        })
    }

    private func delete(_ payment: Payment) {
        let ledger = Ledger(context: context)
        do {
            if let snapshot = try ledger.deletePayment(payment) {
                deletions += 1
                let what = String(localized: "\(payment.from?.name ?? "") paid \(payment.to?.name ?? "")")
                router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(what)")) { try ledger.restore(snapshot) }
            }
        } catch {
            saveFailed = true
        }
    }
}

/// An amount with its home value: on one line ("€84.00 · 5.166 ден"), stacked at accessibility sizes.
struct AmountWithHome: View {
    let money: Money
    var suffix: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                text(MoneyText(money))
                HomeValueText(money: money)
            }
        } else {
            text(MoneyText(money, showsHome: true))
        }
    }

    @ViewBuilder private func text(_ amount: MoneyText) -> some View {
        if let suffix {
            HStack(spacing: Spacing.xs) { amount; Text(suffix) }
        } else {
            amount
        }
    }
}

/// "Ana pays Marko €20.00" with Mark as paid under the text.
private struct PlanRow: View {
    let trip: Trip
    let transfer: Transfer
    let markPaid: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let from = trip.person(transfer.from), to = trip.person(transfer.to)
        let amount = Money(minorUnits: transfer.amountMinor, currency: trip.currencyCode)
        let sentence = String(localized: "\(from?.name ?? "") pays \(to?.name ?? "")")
        HStack(alignment: .top, spacing: Spacing.m) {
            if let from, let to, !typeSize.isAccessibilitySize {
                HStack(spacing: -Spacing.s) {
                    PersonAvatar(from, size: .small)
                    PersonAvatar(to, size: .small)
                        .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sentence)
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    AmountWithHome(money: amount).font(.headline)
                }
                .accessibilityElement(children: .combine)
                Button("Mark as paid", action: markPaid)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .accessibilityLabel(Text("Mark as paid, \(sentence), \(MoneyText.string(amount))"))
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

/// Paid, share, what was paid back or received, and the balance in words.
private struct BalanceRow: View {
    let person: Person
    let balance: Balance
    let currency: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            if !typeSize.isAccessibilitySize { PersonAvatar(person) }
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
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

    /// "Paid 515,50 € · share 237,11 € · received 278,39 €": the parts add up to the balance.
    private var details: String {
        var parts = [String(localized: "Paid \(MoneyText.string(money(balance.paid)))"),
                     String(localized: "share \(MoneyText.string(money(balance.share)))")]
        if balance.settled > 0 { parts.append(String(localized: "paid back \(MoneyText.string(money(balance.settled)))")) }
        if balance.settled < 0 { parts.append(String(localized: "received \(MoneyText.string(money(-balance.settled)))")) }
        return parts.joined(separator: " · ")
    }

    private func money(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: currency) }
}

private struct PaymentRow: View {
    let payment: Payment
    let currency: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let amount = Money(minorUnits: payment.amountMinor, currency: currency)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(payment.from?.name ?? "") paid \(payment.to?.name ?? "")")
                Text(details).font(.subheadline).foregroundStyle(.secondary)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
            AmountWithHome(money: amount)
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        [payment.date.formatted(date: .abbreviated, time: .shortened), payment.note.nilIfEmpty].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Mark as paid: the amount (prefilled, editable for a partial payment), the date and a note.
struct MarkPaidSheet: View {
    let trip: Trip
    let planned: PlannedPayment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var amountText: String
    @State private var date = Date.now
    @State private var note = ""
    @State private var keypadShown = false
    @State private var saveFailed = false
    @State private var saves = 0
    @FocusState private var noteFocused: Bool

    init(trip: Trip, planned: PlannedPayment) {
        self.trip = trip
        self.planned = planned
        _amountText = State(initialValue: Money(minorUnits: planned.amountMinor, currency: trip.currencyCode).plainString)
    }

    private var amount: Money? {
        guard let value = Decimal(string: amountText, locale: Locale(identifier: "en_US_POSIX")),
              let money = Money(decimal: value, currency: trip.currencyCode), money.minorUnits > 0 else { return nil }
        return money
    }

    var body: some View {
        let from = trip.person(planned.from), to = trip.person(planned.to)
        NavigationStack {
            Form {
                Section {
                    Button {
                        noteFocused = false
                        keypadShown = true
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                            Text(amount?.formatted() ?? Money.zero(trip.currencyCode).formatted())
                                .font(.system(.largeTitle, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(amount == nil ? .secondary : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                            Spacer(minLength: Spacing.s)
                            Image(systemName: "pencil")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Amount"))
                    .accessibilityValue(Text(amount?.formatted() ?? ""))
                    .accessibilityHint(Text("Shows the keypad"))
                } header: {
                    Text("\(from?.name ?? "") pays \(to?.name ?? "")")
                } footer: {
                    if let amount, amount.minorUnits < planned.amountMinor {
                        Text("A partial payment. The rest stays in the plan.")
                    } else if let amount, amount.minorUnits > planned.amountMinor {
                        let extra = Money(minorUnits: amount.minorUnits - planned.amountMinor, currency: trip.currencyCode)
                        Text("\(Text(MoneyText.string(extra)).monospacedDigit()) more than \(from?.name ?? "") owes. \(to?.name ?? "") will owe it back.")
                    } else {
                        Text("Tap the amount to change it for a partial payment.")
                    }
                }
                Section {
                    DatePicker("Date", selection: $date)
                    TextField("Note", text: $note, prompt: Text("Cash, Revolut…"), axis: .vertical)
                        .focused($noteFocused)
                }
            }
            .navigationTitle("Mark as paid")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: noteFocused) { _, focused in if focused { keypadShown = false } }
            .safeAreaInset(edge: .bottom) {
                if keypadShown {
                    AmountKeypad(text: $amountText, fractionDigits: CurrencyInfo.digits(for: trip.currencyCode))
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.s)
                        .background(.bar)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(from: from, to: to) }.disabled(amount == nil || from == nil || to == nil)
                }
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: saves)
        }
        .presentationDetents(keypadShown ? [.large] : [.medium, .large])
    }

    private func save(from: Person?, to: Person?) {
        guard let from, let to, let amount else { return }
        do {
            try Ledger(context: context).addPayment(from: from, to: to, amountMinor: amount.minorUnits, date: date, note: note, in: trip)
            saves += 1
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
