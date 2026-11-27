import DelimeCore
import SwiftUI

typealias EditorFocus = FocusState<PurchaseEditorField?>.Binding

enum PurchaseEditorField: Hashable { case name, note, rate, homeRate(String), payer(UUID), split(UUID) }

// MARK: - Paid by

/// One payer for the whole amount by default; more payers each with an amount.
struct PaidBySection: View {
    @Binding var form: PurchaseForm
    let trip: Trip
    var focus: EditorFocus

    var body: some View {
        Section {
            if form.payers.count <= 1 {
                // One payer: the row says "Paid by", so the section has no header.
                Picker(selection: singlePayer) {
                    ForEach(trip.sortedPeople) { person in
                        Text(person.name).tag(Optional(person.id))
                    }
                } label: {
                    Text("Paid by")
                }
            } else {
                ForEach($form.payers) { $line in
                    if let person = trip.person(line.personID) {
                        AmountEntryRow(person: person, text: $line.text, suffix: CurrencySymbol.symbol(for: form.currency))
                            .focused(focus, equals: .payer(person.id))
                            .swipeActions {
                                Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                    form.payers.removeAll { $0.personID == person.id }
                                }
                            }
                    }
                }
            }
            let others = trip.sortedPeople.filter { person in !form.payers.contains { $0.personID == person.id } }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { person in
                        Button(person.name) { addPayer(person.id) }
                    }
                } label: {
                    Label("Add payer", systemImage: "plus.circle")
                }
            }
        } header: {
            if form.payers.count > 1 { Text("Paid by") }
        } footer: {
            if form.payers.count > 1, let amount = form.amount, let paid = form.payerPortions(total: amount) {
                let left = amount.minorUnits - paid.reduce(0) { $0 + $1.amountMinor }
                RemainderText(left: Money(minorUnits: left, currency: form.currency))
            }
        }
    }

    private var singlePayer: Binding<UUID?> {
        Binding(get: { form.payers.first?.personID }, set: { id in form.payers = id.map { [.init(personID: $0)] } ?? [] })
    }

    /// The first payer keeps the whole amount until the others are typed in.
    private func addPayer(_ id: UUID) {
        if form.payers.count == 1, let amount = form.amount {
            form.payers[0].text = PurchaseForm.editable(amount)
        }
        form.payers.append(.init(personID: id))
        focus.wrappedValue = .payer(id)
    }
}

/// "€12.00 left to assign" or "€3.00 over"; nothing when it adds up.
struct RemainderText: View {
    let left: Money

    var body: some View {
        if left.minorUnits > 0 {
            Text("\(Text(MoneyText.string(left)).monospacedDigit()) left to assign")
        } else if left.minorUnits < 0 {
            Text("\(Text(MoneyText.string(-left)).monospacedDigit()) over").foregroundStyle(.red)
        }
    }
}

/// A person with an amount field. Inline at regular sizes (fixed field and trailing columns, so
/// rows line up), stacked at accessibility sizes.
struct AmountEntryRow: View {
    let person: Person
    @Binding var text: String
    let suffix: String
    var trailing: Money?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.m) {
                    PersonAvatar(person, size: .small)
                    Text(person.name)
                }
                HStack(spacing: Spacing.xs) {
                    field.frame(maxWidth: .infinity)
                    Text(verbatim: suffix).foregroundStyle(.secondary)
                }
                if let trailing { MoneyText(trailing).foregroundStyle(.secondary) }
            }
        } else {
            HStack(spacing: Spacing.m) {
                PersonAvatar(person, size: .small)
                Text(person.name).lineLimit(1).layoutPriority(1)
                Spacer(minLength: Spacing.s)
                // Percent and shares are short numbers beside a computed amount; amounts get more room.
                field.frame(width: trailing == nil ? 96 : 52)
                Text(verbatim: suffix).foregroundStyle(.secondary).fixedSize()
                if let trailing {
                    MoneyText(trailing)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 72, alignment: .trailing)
                }
            }
        }
    }

    private var field: some View {
        TextField("0", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
            .monospacedDigit()
            .accessibilityLabel(Text("\(person.name), \(suffix)"))
    }
}

enum CurrencySymbol {
    /// What `Money.formatted` shows for the code: "€", "$", "ден".
    static func symbol(for code: String, locale: Locale = .current) -> String {
        if code.uppercased() == "MKD" { return "ден" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = code
        return formatter.currencySymbol
    }
}

// MARK: - Split

/// Equal (people switched in and out), Exact, Percent or Shares; all reconcile exactly.
struct SplitSection: View {
    @Binding var form: PurchaseForm
    let trip: Trip
    let context: PurchaseForm.Context
    var focus: EditorFocus

    var body: some View {
        Section {
            Picker("Split", selection: mode) {
                Text("Equal").tag(SplitMode.equal)
                Text("Exact").tag(SplitMode.exact)
                Text("Percent").tag(SplitMode.percent)
                Text("Shares").tag(SplitMode.shares)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            ForEach(trip.sortedPeople) { person in row(person) }
        } header: {
            Text("Split between")
        } footer: {
            footer
        }
    }

    private var mode: Binding<SplitMode> {
        Binding(get: { form.splitMode }, set: { form.switchMode(to: $0, context: context) })
    }

    /// Each person's computed part, for the trailing figure.
    private var parts: [UUID: Int64] {
        guard let amount = form.amount, let split = form.splitPortions(total: amount, context: context) else { return [:] }
        return Dictionary(split.map { ($0.personID, $0.amountMinor) }, uniquingKeysWith: +)
    }

    @ViewBuilder private func row(_ person: Person) -> some View {
        let part = parts[person.id].map { Money(minorUnits: $0, currency: form.currency) }
        switch form.splitMode {
        case .equal:
            let isIn = form.included.contains(person.id)
            Button {
                if isIn { form.included.remove(person.id) } else { form.included.insert(person.id) }
            } label: {
                HStack(spacing: Spacing.m) {
                    Image(systemName: isIn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isIn ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    PersonAvatar(person, size: .small)
                    Text(person.name)
                    Spacer(minLength: Spacing.s)
                    if let part, isIn { MoneyText(part).foregroundStyle(.secondary) }
                }
                .contentShape(.rect)
            }
            .tint(.primary)
            .accessibilityAddTraits(isIn ? .isSelected : [])
        case .exact:
            AmountEntryRow(person: person, text: binding(\.exactTexts, person.id), suffix: CurrencySymbol.symbol(for: form.currency))
                .focused(focus, equals: .split(person.id))
        case .percent:
            AmountEntryRow(person: person, text: binding(\.percentTexts, person.id), suffix: "%", trailing: part)
                .focused(focus, equals: .split(person.id))
        case .shares:
            AmountEntryRow(person: person, text: binding(\.shareTexts, person.id),
                           suffix: Int(form.shareTexts[person.id] ?? "") == 1 ? String(localized: "share") : String(localized: "shares"),
                           trailing: part)
                .keyboardType(.numberPad)
                .focused(focus, equals: .split(person.id))
        }
    }

    private func binding(_ path: WritableKeyPath<PurchaseForm, [UUID: String]>, _ id: UUID) -> Binding<String> {
        Binding(get: { form[keyPath: path][id] ?? "" }, set: { form[keyPath: path][id] = $0 })
    }

    @ViewBuilder private var footer: some View {
        if let amount = form.amount {
            switch form.splitMode {
            case .equal:
                let count = form.included.count
                if count > 0, let each = SplitMath.equal(amount.minorUnits, count: count).last {
                    let low = Money(minorUnits: each, currency: form.currency)
                    if amount.minorUnits % Int64(count) == 0 {
                        Text("\(Text(MoneyText.string(low)).monospacedDigit()) each")
                    } else {
                        Text("About \(Text(MoneyText.string(low)).monospacedDigit()) each; the first get the extra \(Text(MoneyText.string(Money(minorUnits: 1, currency: form.currency))).monospacedDigit())")
                    }
                }
            case .exact:
                if let split = form.splitPortions(total: amount, context: context) {
                    RemainderText(left: Money(minorUnits: amount.minorUnits - split.reduce(0) { $0 + $1.amountMinor }, currency: form.currency))
                }
            case .percent:
                let total = trip.sortedPeople.compactMap { form.basisPoints(form.percentTexts[$0.id]) }.reduce(0, +)
                if total != 10_000 { Text("Adds up to \(PurchaseForm.percentText(total))%") }
            case .shares:
                EmptyView()
            }
        }
    }
}
