import DelimeCore
import SwiftUI

typealias EditorFocus = FocusState<PurchaseEditorField?>.Binding

enum PurchaseEditorField: Hashable { case name, note, rate, homeRate(String), payer(UUID), split(UUID) }

// MARK: - Who paid, who shares

/// "Paid by" and "Split" right under the amount, so who paid and who shares it are in view while
/// the keypad is up (a wrong payer is the easiest mistake to save). Each is a menu; the sections
/// below hold the amounts for several payers and for Exact, Percent and Shares.
struct PaidSplitSection: View {
    @Binding var form: PurchaseForm
    let trip: Trip
    let context: PurchaseForm.Context
    var focus: EditorFocus
    /// Scrolls to the split section, where Exact, Percent and Shares are chosen and typed.
    let showSplit: () -> Void

    var body: some View {
        Section {
            Menu {
                Picker(selection: singlePayer) {
                    ForEach(trip.sortedPeople) { person in
                        Text(person.name).tag(Optional(person.id))
                    }
                } label: {
                    Text("Paid by")
                }
                .pickerStyle(.inline)
                let others = trip.sortedPeople.filter { person in !form.payers.contains { $0.personID == person.id } }
                if !others.isEmpty, form.payers.count >= 1 {
                    Menu {
                        ForEach(others) { person in
                            Button(person.name) { PaidBySection.addPayer(person.id, to: &form, focus: focus) }
                        }
                    } label: {
                        Label("Several people paid", systemImage: "person.2")
                    }
                }
            } label: {
                SummaryRow(title: String(localized: "Paid by"), value: payerSummary, people: payerPeople)
            }
            .tint(.primary)
            .accessibilityHint(Text("Choose who paid"))
            Menu {
                Toggle("Everyone, equally", isOn: everyone)
                Section("Equally between") {
                    ForEach(trip.sortedPeople) { person in
                        Toggle(person.name, isOn: included(person.id))
                            .menuActionDismissBehavior(.disabled)
                    }
                }
                // The mode itself is chosen in the split section, which this scrolls to.
                Button("Exact, percent or shares…", action: showSplit)
            } label: {
                SummaryRow(title: String(localized: "Split"), value: splitSummary, people: [])
            }
            .tint(.primary)
            .accessibilityHint(Text("Choose who shares it"))
        }
    }

    private var singlePayer: Binding<UUID?> {
        Binding(get: { form.payers.count == 1 ? form.payers[0].personID : nil },
                set: { id in form.payers = id.map { [.init(personID: $0)] } ?? [] })
    }

    private var payerPeople: [Person] { form.payers.compactMap { trip.person($0.personID) } }

    private var payerSummary: String {
        let names = payerPeople.map(\.name)
        switch names.count {
        case 0: return String(localized: "Choose")
        case 1, 2: return names.formatted(.list(type: .and))
        default: return inflected("\(names[0]) and ^[\(names.count - 1) other](inflect: true)")
        }
    }

    private var splitSummary: String {
        switch form.splitMode {
        case .equal:
            let people = trip.sortedPeople.filter { form.included.contains($0.id) }
            if people.isEmpty { return String(localized: "Nobody") }
            if people.count == trip.people.count { return String(localized: "Everyone, equally") }
            if people.count <= 2 { return people.map(\.name).formatted(.list(type: .and)) }
            return String(localized: "\(people.count) of \(trip.people.count), equally")
        case .exact: return String(localized: "Exact amounts")
        case .percent: return String(localized: "Percent")
        case .shares: return String(localized: "Shares")
        }
    }

    private var everyone: Binding<Bool> {
        Binding(get: { form.splitMode == .equal && trip.people.allSatisfy { form.included.contains($0.id) } },
                set: { _ in
                    form.splitMode = .equal
                    form.included = Set(context.people)
                })
    }

    private func included(_ id: UUID) -> Binding<Bool> {
        Binding(get: { form.splitMode == .equal && form.included.contains(id) }, set: { isIn in
            if form.splitMode != .equal { form.switchMode(to: .equal, context: context) }
            if isIn { form.included.insert(id) } else { form.included.remove(id) }
        })
    }

}

/// A menu row that reads like a picker: the title, then the value with the people's avatars.
private struct SummaryRow: View {
    let title: String
    let value: String
    let people: [Person]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            Text(title).foregroundStyle(.primary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
            HStack(spacing: Spacing.s) {
                if !typeSize.isAccessibilitySize, people.count == 1, let person = people.first {
                    PersonAvatar(person, size: .small).accessibilityHidden(true)
                }
                Text(value)
                    .foregroundStyle(Color.brand)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.brand)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 32)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Several payers

/// Each payer's amount, when several people paid (one payer is chosen in `PaidSplitSection`).
struct PaidBySection: View {
    @Binding var form: PurchaseForm
    let trip: Trip
    var focus: EditorFocus

    var body: some View {
        if form.payers.count > 1 {
        Section {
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
            let others = trip.sortedPeople.filter { person in !form.payers.contains { $0.personID == person.id } }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { person in
                        Button(person.name) { Self.addPayer(person.id, to: &form, focus: focus) }
                    }
                } label: {
                    Label("Add payer", systemImage: "plus.circle")
                }
            }
        } header: {
            Text("Paid by")
        } footer: {
            if let amount = form.amount, let paid = form.payerPortions(total: amount) {
                let left = amount.minorUnits - paid.reduce(0) { $0 + $1.amountMinor }
                RemainderText(left: Money(minorUnits: left, currency: form.currency))
            }
        }
        .id(PurchaseEditorAnchor.payers)
        }
    }

    /// The first payer keeps the whole amount until the others are typed in.
    static func addPayer(_ id: UUID, to form: inout PurchaseForm, focus: EditorFocus) {
        if form.payers.count == 1, let amount = form.amount {
            form.payers[0].text = PurchaseForm.editable(amount)
        }
        form.payers.append(.init(personID: id))
        focus.wrappedValue = .payer(id)
    }
}

/// Scroll targets in the purchase editor.
enum PurchaseEditorAnchor: Hashable { case payers, split }

/// "€12.00 left to assign" or "€3.00 over"; nothing when it adds up.
struct RemainderText: View {
    let left: Money

    var body: some View {
        if left.minorUnits > 0 {
            Text("\(Text(MoneyText.string(left)).monospacedDigit()) left to assign")
        } else if left.minorUnits < 0 {
            Text("\(Text(MoneyText.string(-left)).monospacedDigit()) over").foregroundStyle(CategoryPalette.fill(0))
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
        .id(PurchaseEditorAnchor.split)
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
                        Text("\(Text(MoneyText.string(low)).monospacedDigit()) or \(Text(MoneyText.string(Money(minorUnits: each + 1, currency: form.currency))).monospacedDigit()) each")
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
