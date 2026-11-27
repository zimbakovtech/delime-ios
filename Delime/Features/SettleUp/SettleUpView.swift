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
    @State private var recording: PlannedPayment?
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
                    // Money rarely moves exactly as planned: Eva hands Marko cash instead of paying Ana.
                    Button {
                        if let first = plan.first { recording = PlannedPayment(from: first.from, to: first.to, amountMinor: 0) }
                    } label: {
                        Label("Record a different payment", systemImage: "plus.circle")
                    }
                }
                Section {
                    Toggle("Simplify debts", isOn: simplify)
                } footer: {
                    Text(trip.simplifyDebts
                         ? "The fewest payments that settle everyone. Turn off to pay each person back directly."
                         : "Each person pays back the people they owe directly.")
                }
            }
            Section("Balances") {
                ForEach(Array(zip(trip.sortedPeople, trip.balances)), id: \.0.id) { person, balance in
                    NavigationLink(value: Destination.person(trip: trip.id, person: person.id)) {
                        PersonBalanceRow(name: person.name, colorIndex: person.colorIndex, balance: balance, currency: trip.currencyCode)
                    }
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // The plan and balances as text, for the group chat.
                ShareLink(item: ShareText.settleUp(trip), preview: SharePreview(Text("Settle up · \(trip.name)"))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $paying) { MarkPaidSheet(trip: trip, planned: $0) }
        .sheet(item: $recording) { MarkPaidSheet(trip: trip, planned: $0, choosesPeople: true) }
        .saveErrorAlert(isPresented: $saveFailed)
        .sensoryFeedback(.impact(weight: .light), trigger: deletions)
        .onAppear {
            #if DEBUG
            if DebugLaunch.route == "markPaid", let first = plan.first {
                paying = PlannedPayment(from: first.from, to: first.to, amountMinor: first.amountMinor)
            }
            if DebugLaunch.route == "recordPayment", let first = plan.first {
                recording = PlannedPayment(from: first.from, to: first.to, amountMinor: 0)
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

/// "Ana pays Marko €20.00" with Mark as paid beside it; stacked at accessibility sizes.
private struct PlanRow: View {
    let trip: Trip
    let transfer: Transfer
    let markPaid: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let amount = Money(minorUnits: transfer.amountMinor, currency: trip.currencyCode)
        let sentence = String(localized: "\(trip.person(transfer.from)?.name ?? "") pays \(trip.person(transfer.to)?.name ?? "")")
        let summary = VStack(alignment: .leading, spacing: 2) {
            Text(sentence)
            AmountWithHome(money: amount).font(.headline)
        }
        .accessibilityElement(children: .combine)
        let button = Button("Mark as paid", action: markPaid)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityLabel(Text("Mark as paid, \(sentence), \(MoneyText.string(amount))"))
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.s) {
                summary
                // Full width, so a two-line label doesn't make an oval.
                button.controlSize(.large).frame(maxWidth: .infinity).buttonBorderShape(.roundedRectangle(radius: Radius.control))
            }
            .padding(.vertical, Spacing.xs)
        } else {
            HStack(spacing: Spacing.m) {
                summary
                Spacer(minLength: 0)
                button.frame(minHeight: 44)
            }
        }
    }
}

struct PaymentRow: View {
    let payment: Payment
    let currency: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
        VStack(alignment: .leading, spacing: 2) {
            layout {
                Text("\(payment.from?.name ?? "") paid \(payment.to?.name ?? "")")
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                MoneyText(Money(minorUnits: payment.amountMinor, currency: currency))
            }
            Group {
                Text(payment.date.formatted(date: .abbreviated, time: .shortened))
                if !payment.note.isEmpty { Text(payment.note) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mark as paid: the amount (prefilled, editable for a partial payment), the date and a note.
/// With `choosesPeople`, a payment outside the plan: who paid whom, and the amount on the keypad.
struct MarkPaidSheet: View {
    let trip: Trip
    let planned: PlannedPayment
    let choosesPeople: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var fromID: UUID
    @State private var toID: UUID
    @State private var amountText: String
    @State private var date = Date.now
    @State private var note = ""
    @State private var keypadShown: Bool
    @State private var saveFailed = false
    @State private var saves = 0
    @FocusState private var noteFocused: Bool

    init(trip: Trip, planned: PlannedPayment, choosesPeople: Bool = false) {
        self.trip = trip
        self.planned = planned
        self.choosesPeople = choosesPeople
        _fromID = State(initialValue: planned.from)
        _toID = State(initialValue: planned.to)
        _amountText = State(initialValue: choosesPeople ? "" : Money(minorUnits: planned.amountMinor, currency: trip.currencyCode).plainString)
        _keypadShown = State(initialValue: choosesPeople)
    }

    private var initialText: String {
        choosesPeople ? "" : Money(minorUnits: planned.amountMinor, currency: trip.currencyCode).plainString
    }

    private var amount: Money? {
        guard let value = Decimal(string: amountText, locale: Locale(identifier: "en_US_POSIX")),
              let money = Money(decimal: value, currency: trip.currencyCode), money.minorUnits > 0 else { return nil }
        return money
    }

    var body: some View {
        let from = trip.person(fromID), to = trip.person(toID)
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
                            if !keypadShown {
                                Image(systemName: "pencil")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Amount"))
                    .accessibilityValue(Text(amount?.formatted() ?? ""))
                    .accessibilityHint(Text("Shows the keypad"))
                } header: {
                    if !choosesPeople { Text("\(from?.name ?? "") pays \(to?.name ?? "")") }
                } footer: {
                    if choosesPeople {
                        EmptyView()
                    } else if let amount, amount.minorUnits < planned.amountMinor {
                        Text("A partial payment. The rest stays in the plan.")
                    } else if let amount, amount.minorUnits > planned.amountMinor {
                        let extra = Money(minorUnits: amount.minorUnits - planned.amountMinor, currency: trip.currencyCode)
                        Text("\(Text(MoneyText.string(extra)).monospacedDigit()) more than \(from?.name ?? "") owes. \(to?.name ?? "") will owe it back.")
                    } else {
                        Text("Tap the amount to change it for a partial payment.")
                    }
                }
                if choosesPeople {
                    Section {
                        Picker("From", selection: $fromID) {
                            ForEach(trip.sortedPeople) { Text($0.name).tag($0.id) }
                        }
                        Picker("To", selection: $toID) {
                            ForEach(trip.sortedPeople) { Text($0.name).tag($0.id) }
                        }
                    } footer: {
                        if fromID == toID {
                            Text("Choose two different people.")
                        } else {
                            // What each one owes or gets back now, to check the payment against.
                            Text([fromID, toID].map { id in
                                "\(trip.person(id)?.name ?? "") \(BalanceWords.net(trip.balance(of: id).net, currency: trip.currencyCode))"
                            }.joined(separator: " · ")).monospacedDigit()
                        }
                    }
                }
                Section {
                    DatePicker("Date", selection: $date)
                    TextField("Note", text: $note, prompt: Text("Cash, Revolut…"), axis: .vertical)
                        .focused($noteFocused)
                }
            }
            .navigationTitle(choosesPeople ? "Record payment" : "Mark as paid")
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
                    Button("Save") { save(from: from, to: to) }.disabled(amount == nil || from == nil || to == nil || fromID == toID)
                }
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: saves)
        }
        .presentationDetents(keypadShown ? [.large] : [.medium, .large])
        // A partial amount or a note isn't lost to a swipe (DECISIONS #35).
        .interactiveDismissDisabled(!note.isEmpty || amountText != initialText)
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
