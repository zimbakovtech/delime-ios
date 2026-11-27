import DelimeCore
import PhotosUI
import SwiftData
import SwiftUI

/// The one add/edit sheet (SPEC §5.4): amount first on the keypad, then name, category, paid by,
/// split, date, note and receipts. With the defaults a purchase takes the amount, a name and Save.
struct PurchaseEditorSheet: View {
    let tripID: UUID
    let purchaseID: UUID?
    @Query private var trips: [Trip]
    @Query private var purchases: [Purchase]

    init(tripID: UUID, purchaseID: UUID?) {
        self.tripID = tripID
        self.purchaseID = purchaseID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
        let id = purchaseID ?? UUID()
        _purchases = Query(filter: #Predicate<Purchase> { $0.id == id })
    }

    var body: some View {
        if let trip = trips.first {
            PurchaseEditor(trip: trip, purchase: purchases.first)
        } else {
            ContentUnavailableView("This trip was deleted", systemImage: "suitcase")
        }
    }
}

extension Drafts {
    static func purchaseKey(trip: UUID, purchase: UUID?) -> String {
        purchase.map { "purchase-\($0.uuidString)" } ?? "new-purchase-\(trip.uuidString)"
    }
}

private struct PurchaseEditor: View {
    let trip: Trip
    let purchase: Purchase?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @State private var form: PurchaseForm
    @State private var initial: PurchaseForm
    @State private var keypadShown: Bool
    @State private var picksCurrency = false
    @State private var picksCategory = false
    @State private var saveFailed = false
    @State private var finished = false
    @State private var saves = 0
    @State private var undo: UndoItem?
    @State private var suggestion: UUID?
    @State private var scans = false
    @State private var viewingScan: ReceiptViewerItem?
    @FocusState private var focus: PurchaseEditorField?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(trip: Trip, purchase: Purchase?) {
        self.trip = trip
        self.purchase = purchase
        let people = trip.sortedPeople.map(\.id)
        var start: PurchaseForm
        if let purchase {
            start = PurchaseForm(purchase)
        } else {
            let lastPayer = trip.purchases.max { $0.createdAt < $1.createdAt }?.payers.first?.personID
            start = PurchaseForm(currency: trip.currencyCode, payer: lastPayer.flatMap { id in people.contains(id) ? id : nil } ?? people.first,
                                 people: people)
        }
        #if DEBUG
        if purchase == nil, DebugLaunch.state == "suggest" { start.amountText = "45"; start.name = "Бензин" }
        #endif
        _initial = State(initialValue: start)
        var current = Drafts.shared.purchases[Drafts.purchaseKey(trip: trip.id, purchase: purchase?.id)] ?? start
        // A kept draft may name someone removed from the trip since; the split is filtered already.
        current.payers.removeAll { !people.contains($0.personID) }
        // A scan from the trip's add menu goes on top of a kept draft, as a scan inside the sheet does.
        if purchase == nil, let scan = Router.shared.prefill { current.apply(scan) }
        _form = State(initialValue: current)
        _keypadShown = State(initialValue: purchase == nil && current.amountText.isEmpty)
    }

    private var tripContext: PurchaseForm.Context {
        PurchaseForm.Context(people: trip.sortedPeople.map(\.id), currency: trip.currencyCode, rates: Settings.rateTable)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                amountSection
                PaidSplitSection(form: $form, trip: trip, context: tripContext, focus: $focus) {
                    focus = nil
                    keypadShown = false
                    withAnimation(.snappy) { proxy.scrollTo(PurchaseEditorAnchor.split, anchor: .top) }
                }
                Section {
                    TextField("What was it?", text: $form.name, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focus, equals: .name)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                    CategoryRow(selection: $form.categoryID, picked: $form.categoryPicked, showsMore: $picksCategory, suggestion: suggestion)
                }
                PaidBySection(form: $form, trip: trip, focus: $focus)
                SplitSection(form: $form, trip: trip, context: tripContext, focus: $focus)
                Section {
                    DatePicker("Date", selection: $form.date, displayedComponents: [.date, .hourAndMinute])
                    TextField("Note", text: $form.note, axis: .vertical)
                        .focused($focus, equals: .note)
                }
                ReceiptsSection(fileNames: $form.receiptFileNames, undo: $undo) { scans = true }
                if let purchase {
                    Section {
                        Button("Delete purchase", role: .destructive) { delete(purchase) }
                    }
                }
            }
            .onChange(of: form.payers.count) { old, new in
                // "Several people paid": the new payer's amount field is in the section below.
                if new > old, old >= 1 {
                    keypadShown = false
                    withAnimation(.snappy) { proxy.scrollTo(PurchaseEditorAnchor.payers, anchor: .top) }
                }
            }
            }
            // Compact, so Paid by and Split stay above the keypad at large text sizes too.
            .listSectionSpacing(.compact)
            .navigationTitle(purchase == nil ? "New purchase" : "Edit purchase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .onChange(of: focus) { _, field in if field != nil { keypadShown = false } }
            .sheet(isPresented: $picksCurrency) {
                CurrencyPicker(selection: currencySelection,
                               suggested: [trip.currencyCode, Settings.homeCurrency, "EUR"] + Settings.recentCurrencies)
            }
            .sheet(isPresented: $picksCategory) {
                CategoryPickerSheet(selection: $form.categoryID) { form.categoryPicked = true }
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: saves)
            .undoToast($undo)
            .onDisappear(perform: keepDraft)
            .task(id: form.name) { await suggestCategory() }
            .onAppear { Router.shared.prefill = nil }
            .fullScreenCover(item: $viewingScan) { ReceiptViewer(item: $0) }
            .sheet(isPresented: $scans) {
                ReceiptScannerSheet(tripCurrency: trip.currencyCode) { scan in
                    form.apply(scan)
                    keypadShown = false
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Amount

    private var amountSection: some View {
        Section {
            // Amount and currency chip side by side at every size (the amount scales down; the chip stops
            // growing at the first accessibility size), so Paid by and Split stay above the keypad.
            HStack(alignment: .center, spacing: Spacing.s) {
                Button {
                    focus = nil
                    keypadShown = true
                } label: {
                    Text(amountDisplay)
                        .font(.system(.largeTitle, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(form.amountText.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Amount"))
                .accessibilityValue(Text(amountDisplay))
                .accessibilityHint(Text("Shows the keypad"))
                Button {
                    picksCurrency = true
                } label: {
                    Text(verbatim: form.currency)
                        .font(.headline)
                        .padding(.horizontal, Spacing.m)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel(Text("Currency, \(form.currency)"))
                .accessibilityShowsLargeContentViewer()
            }
            if form.source == .scanned, let photo = form.receiptFileNames.first {
                Button {
                    viewingScan = ReceiptViewerItem(fileNames: form.receiptFileNames, index: 0)
                } label: {
                    HStack(spacing: Spacing.m) {
                        ReceiptThumbnail(fileName: photo, size: CGSize(width: 44, height: 58))
                        Text("Check against the receipt")
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .tint(.primary)
            }
            ForEach(form.missingHomeRates(tripContext), id: \.self) { code in
                RateRow(from: code, to: Settings.homeCurrency, text: homeRateBinding(code))
                    .focused($focus, equals: .homeRate(code))
            }
            if form.currency != trip.currencyCode, form.missingHomeRates(tripContext).isEmpty {
                let inverted = form.rateIsInverted(tripContext)
                RateRow(from: inverted ? trip.currencyCode : form.currency, to: inverted ? form.currency : trip.currencyCode, text: rateBinding)
                    .focused($focus, equals: .rate)
                if let converted = form.tripAmount(tripContext) {
                    LabeledContent("In \(trip.currencyCode)") { MoneyText(converted) }
                }
            }
        } footer: {
            if form.currency != trip.currencyCode {
                Text("This purchase keeps this rate when you change rates in Settings.")
            }
        }
    }

    private var amountDisplay: String {
        guard let amount = form.amount else {
            return form.amountText.isEmpty ? Money.zero(form.currency).formatted() : form.amountText
        }
        // Keep a trailing separator or zero visible while typing ("12." or "12.50").
        if form.amountText.contains(".") {
            let typed = form.amountText.split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) ?? ""
            if typed.count < CurrencyInfo.digits(for: form.currency) {
                return form.amountText.replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".") + " " + form.currency
            }
        }
        return amount.formatted()
    }

    private var currencySelection: Binding<String> {
        Binding(get: { form.currency }, set: { code in
            form.currency = code
            form.amountText = AmountKeypad.clamp(form.amountText, fractionDigits: CurrencyInfo.digits(for: code))
            form.lockedRate = nil
            form.rateInput = nil
        })
    }

    private var rateBinding: Binding<String> {
        Binding(get: {
            form.rateInput ?? form.rateDisplay(tripContext)
        }, set: { form.rateInput = $0 })
    }

    private func homeRateBinding(_ code: String) -> Binding<String> {
        Binding(get: { form.homeRateTexts[code] ?? "" }, set: { form.homeRateTexts[code] = $0 })
    }

    // MARK: - Bottom bar, toolbar

    @ViewBuilder private var bottomBar: some View {
        let problem = form.problem(tripContext).flatMap { $0 == .noAmount && form.amountText.isEmpty ? nil : $0 }
        if problem != nil || keypadShown {
        VStack(spacing: Spacing.s) {
            if let problem {
                Text(Self.message(problem))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(Text("Can’t save yet: \(Self.message(problem))"))
            }
            if keypadShown {
                AmountKeypad(text: $form.amountText, fractionDigits: form.digits)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .background(.bar)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                Drafts.shared.purchases[Drafts.purchaseKey(trip: trip.id, purchase: purchase?.id)] = nil
                finished = true
                dismiss()
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save).disabled(form.problem(tripContext) != nil)
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { focus = nil }
        }
    }

    static func message(_ problem: PurchaseForm.Problem) -> String {
        switch problem {
        case .noPeople: String(localized: "Add people to this trip first")
        case .noAmount: String(localized: "Type an amount")
        case .missingRate(let code): String(localized: "Add a rate for \(code)")
        case .noPayer: String(localized: "Choose who paid")
        case .payersLeft(let money): String(localized: "Paid by: \(money.formatted()) left to assign")
        case .payersOver(let money): String(localized: "Paid by: \(money.formatted()) over")
        case .payersUnreadable: String(localized: "Paid by: check the amounts")
        case .nobodyInSplit: String(localized: "Choose who shares it")
        case .splitLeft(let money): String(localized: "Split: \(money.formatted()) left to assign")
        case .splitOver(let money): String(localized: "Split: \(money.formatted()) over")
        case .splitUnreadable: String(localized: "Split: check the numbers")
        case .percentTotal(let bp): bp < 10_000
            ? String(localized: "Split: \(PurchaseForm.percentText(10_000 - bp))% left to assign")
            : String(localized: "Split: \(PurchaseForm.percentText(bp - 10_000))% over")
        }
    }

    // MARK: - Category suggestion

    /// History and the word list right away, the model after a pause in typing; preselected only
    /// while the owner hasn't picked a category (SPEC §5.6).
    private func suggestCategory() async {
        let name = form.name.trimmed
        guard !name.isEmpty else { return suggestion = nil }
        let suggester = CategorySuggester(context: context)
        var found = suggester.quickSuggestion(for: name)
        if found == nil {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            found = await suggester.modelSuggestion(for: name)
            guard !Task.isCancelled else { return }
        }
        suggestion = found?.id
        if !form.categoryPicked, let found { form.categoryID = found.id }
    }

    // MARK: - Save

    private func save() {
        let context = tripContext
        guard let draft = form.draft(context) else { return }
        let ledger = Ledger(context: self.context)
        do {
            for (code, text) in form.homeRateTexts {
                if let rate = CurrencyConverter.parseRate(text) { Settings.setRate(rate, for: code) }
            }
            if let purchase {
                try ledger.updatePurchase(purchase, with: draft)
            } else {
                try ledger.addPurchase(draft, to: trip)
            }
            Drafts.shared.purchases[Drafts.purchaseKey(trip: trip.id, purchase: purchase?.id)] = nil
            finished = true
            saves += 1
            dismiss()
        } catch {
            saveFailed = true
        }
    }

    private func delete(_ purchase: Purchase) {
        let ledger = Ledger(context: context)
        do {
            let name = purchase.displayName
            if let snapshot = try ledger.deletePurchase(purchase) {
                router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(name)")) { try ledger.restore(snapshot) }
            }
            Drafts.shared.purchases[Drafts.purchaseKey(trip: trip.id, purchase: purchase.id)] = nil
            finished = true
            dismiss()
        } catch {
            saveFailed = true
        }
    }

    private func keepDraft() {
        guard !finished else { return }
        Drafts.shared.purchases[Drafts.purchaseKey(trip: trip.id, purchase: purchase?.id)] = form == initial ? nil : form
    }
}

/// "1 USD = [0.9268] EUR".
struct RateRow: View {
    let from: String
    let to: String
    @Binding var text: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xs) {
                Text(verbatim: "1 \(from) =")
                field(.trailing)
                unit
            }
            // Large text: the rate and its unit stay together on the second line, the field as wide as
            // what's typed.
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: "1 \(from) =")
                HStack(spacing: Spacing.s) {
                    Text(verbatim: text.isEmpty ? String(localized: "Rate") : text)
                        .hidden()
                        .padding(.trailing, Spacing.xs)
                        .overlay(alignment: .leading) { field(.leading) }
                    unit
                }
            }
        }
        .monospacedDigit()
    }

    private func field(_ alignment: TextAlignment) -> some View {
        TextField("Rate", text: $text, prompt: Text("Rate"))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(alignment)
            .accessibilityLabel(Text("\(to) for 1 \(from)"))
    }

    /// Denars read "ден", as in every amount.
    private var unit: some View {
        Text(verbatim: to == "MKD" ? "ден" : to).accessibilityHidden(true)
    }
}
