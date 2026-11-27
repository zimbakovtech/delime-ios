import DelimeCore
import OSLog
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// CSV import (SPEC §5.7): pick or open a file, preview by trip with each person's balance after
/// the import, fix or skip rows, suggest categories, then Import in one write.
struct ImportSheet: View {
    let url: URL?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [CSVLine]?
    /// Planned once per change to `lines`, not on every tick of a row.
    @State private var planned: ImportPlan?
    @State private var included: Set<Int> = []
    @State private var suggested: [Int: String] = [:]
    @State private var error: String?
    @State private var picksFile = false
    @State private var editing: CSVLine?
    @State private var done: Ledger.ImportSummary?
    @State private var suggesting = false
    @State private var saveFailed = false
    @State private var imports = 0

    var body: some View {
        NavigationStack {
            Group {
                if let done {
                    ImportDoneView(summary: done) { dismiss() }
                } else if let planned {
                    preview(planned)
                } else {
                    start
                }
            }
            .navigationTitle("Import CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if done == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
                if let lines, done == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Import") { importRows(lines) }.disabled(included.isEmpty)
                    }
                }
            }
            .fileImporter(isPresented: $picksFile, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
                if case .success(let url) = result { read(url) }
            }
            .sheet(item: $editing) { line in
                ImportRowEditor(line: line, reason: { edited in reason(for: edited) },
                                tripCurrency: { edited in planned?.trips.first { $0.key == edited.tripKey }?.currencyCode }) { edited in
                    replace(edited)
                }
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: imports)
        }
        .interactiveDismissDisabled(lines != nil && done == nil)
        .task {
            if let url, lines == nil { read(url) }
            #if DEBUG
            if let lines, DebugLaunch.state == "importFixture" {
                switch DebugLaunch.arguments.string(forKey: "DelimeImportStep") {
                case "row": editing = plan(lines).entries.first { $0.fix != nil }?.line
                case "done": importRows(lines)
                case "suggest": await suggestCategories(plan(lines))
                default: break
                }
            }
            #endif
        }
    }

    // MARK: - Start

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(CategoryPalette.fill(0))
                        .padding(Spacing.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Radius.card, style: .continuous))
                }
                Text("A Delime CSV file has one row per trip, person, purchase or payment. Nothing is saved until you tap Import.")
                Button {
                    picksFile = true
                } label: {
                    ProminentLabel("Choose a file").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                Text("For example:").font(.subheadline).foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "trip,kind,date,name,amount,currency,paid_by,split")
                        Text(verbatim: "Thassos,purchase,2026-09-09 12:20,Gas,90.00,EUR,Marko,Ana; Marko")
                    }
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .padding(Spacing.m)
                }
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Radius.control, style: .continuous))
            }
            .padding(Spacing.l)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            // A copy iOS made for "Open in Delime" doesn't linger.
            if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        }
        guard let data = try? Data(contentsOf: url) else { return error = String(localized: "This file can’t be read.") }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1250) else {
            return error = String(localized: "This file isn’t text. Choose a CSV file.")
        }
        do {
            let parsed = try DelimeCSV.parse(text)
            lines = parsed
            planned = plan(parsed)
            included = planned?.defaultIncluded ?? []
            error = nil
        } catch CSVError.missingColumns(let columns) {
            error = String(localized: "This isn’t a Delime CSV file. It needs the columns \(columns.formatted(.list(type: .and))).")
        } catch {
            self.error = String(localized: "This file has no rows to import.")
        }
    }

    private func plan(_ lines: [CSVLine]) -> ImportPlan {
        ImportPlanner.plan(lines, existing: Ledger(context: context).existingTripsForImport(), rates: Settings.rateTable,
                           defaultCurrency: Settings.lastTripCurrency)
    }

    // MARK: - Preview

    private func preview(_ plan: ImportPlan) -> some View {
        let toImport = plan.entries.filter { included.contains($0.id) }
        // As the import writes: a new trip only with picked rows, an existing one also for new people.
        let changing = plan.trips.filter { trip in
            trip.entries.contains { included.contains($0.id) && $0.entry != nil } || (trip.existing != nil && !trip.newPeople.isEmpty)
        }
        let fixes = plan.entries.filter { $0.fix != nil }.count
        return List {
            Section {
                Text(summaryLine(toImport, trips: changing.count))
                    .font(.headline)
                if fixes > 0 {
                    Label(inflected("^[\(fixes) row](inflect: true) won’t be imported until fixed"), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(CategoryPalette.fill(0))
                }
                if plan.entries.contains(where: { isOther($0) }) {
                    Button(suggested.isEmpty ? "Suggest categories" : "Suggest again", systemImage: "tag") {
                        Task { await suggestCategories(plan) }
                    }
                    .disabled(suggesting)
                }
            } footer: {
                Text("Compare each person’s balance with the old app before you import.")
            }
            ForEach(plan.trips) { trip in
                ImportTripSection(trip: trip, included: $included, suggested: $suggested) { editing = $0 }
            }
        }
    }

    private func summaryLine(_ entries: [PlannedEntry], trips: Int) -> String {
        let purchases = entries.filter { if case .purchase? = $0.entry { true } else { false } }.count
        let payments = entries.count - purchases
        return inflected("^[\(purchases) purchase](inflect: true) and ^[\(payments) payment](inflect: true) to import in ^[\(trips) trip](inflect: true)")
    }

    private func isOther(_ entry: PlannedEntry) -> Bool {
        guard case .purchase(let purchase)? = entry.entry else { return false }
        return DelimeCSV.key(purchase.category) == "other"
    }

    /// Fills rows filed as Other with the purchase-editor suggestion; each can be reverted.
    private func suggestCategories(_ plan: ImportPlan) async {
        suggesting = true
        defer { suggesting = false }
        let suggester = CategorySuggester(context: context)
        let history = suggester.history()
        for entry in plan.entries where isOther(entry) {
            guard case .purchase(let purchase)? = entry.entry, !purchase.name.isEmpty else { continue }
            if let category = await suggester.suggestion(for: purchase.name, history: history), category.builtIn != .other {
                suggested[entry.id] = category.name
            }
        }
    }

    /// Why an edited row still can't be imported, read against the whole file.
    private func reason(for edited: CSVLine) -> FixReason? {
        guard var lines else { return nil }
        if let index = lines.firstIndex(where: { $0.id == edited.id }) { lines[index] = edited }
        // Trips are planned on their own, so the row's trip is enough (asked on every keystroke).
        return plan(lines.filter { $0.tripKey == edited.tripKey }).entries.first { $0.id == edited.id }?.fix
    }

    private func replace(_ edited: CSVLine) {
        guard var lines else { return }
        if let index = lines.firstIndex(where: { $0.id == edited.id }) { lines[index] = edited }
        self.lines = lines
        suggested[edited.id] = nil // the owner's own edit wins over a suggestion
        let plan = plan(lines)
        planned = plan
        // A row that now reads is included; one that still needs a fix stays out.
        let entry = plan.entries.first { $0.id == edited.id }
        if entry?.entry != nil && entry?.isDuplicate == false { included.insert(edited.id) } else { included.remove(edited.id) }
    }

    private func importRows(_ lines: [CSVLine]) {
        do {
            let plan = plan(lines)
            let readable = Set(plan.entries.filter { $0.entry != nil }.map(\.id))
            done = try Ledger(context: context).importPlan(plan, including: included.intersection(readable), categories: suggested)
            imports += 1
        } catch {
            Logger.store.error("Import failed: \(error.localizedDescription, privacy: .public)")
            saveFailed = true
        }
    }
}

/// One trip in the preview: new or adding to an existing one, counts, total, each person's
/// paid, share and balance after the import, then its rows.
private struct ImportTripSection: View {
    let trip: PlannedTrip
    @Binding var included: Set<Int>
    @Binding var suggested: [Int: String]
    let edit: (CSVLine) -> Void

    var body: some View {
        let preview = trip.preview(including: included)
        Section {
            LabeledContent("Total") { MoneyText(Money(minorUnits: preview.totalMinor, currency: trip.currencyCode)) }
            ForEach(Array(zip(trip.people, preview.balances)), id: \.0.id) { person, balance in
                PersonBalanceRow(name: person.name, isNew: trip.newPeople.contains(person.id) && trip.existing != nil,
                                 balance: balance, currency: trip.currencyCode)
            }
            let fixes = trip.entries.filter { $0.fix != nil }
            if !fixes.isEmpty {
                ForEach(fixes) { entry in ImportRowView(entry: entry, included: $included, suggested: $suggested, edit: edit) }
            }
            let readable = trip.entries.filter { $0.fix == nil }
            if !readable.isEmpty {
                DisclosureGroup {
                    ForEach(readable) { entry in ImportRowView(entry: entry, included: $included, suggested: $suggested, edit: edit) }
                } label: {
                    Text(rowsLabel(readable))
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name.isEmpty ? String(localized: "Rows without a trip") : trip.name)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Text(status(preview))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .textCase(nil)
        } footer: {
            Text(inflected("^[\(preview.purchases) purchase](inflect: true) and ^[\(preview.payments) payment](inflect: true) to import"))
        }
    }

    private func status(_ preview: TripPreview) -> String {
        if trip.existing == nil { return String(localized: "New trip · \(trip.currencyCode)") }
        let adds = preview.purchases + preview.payments > 0 || !trip.newPeople.isEmpty
        return adds ? String(localized: "Adds to this trip in Delime") : String(localized: "Nothing new to add")
    }

    private func rowsLabel(_ entries: [PlannedEntry]) -> String {
        let duplicates = entries.filter(\.isDuplicate).count
        let rows = inflected("^[\(entries.count) row](inflect: true)")
        if duplicates == entries.count { return String(localized: "\(rows), all already in Delime") }
        return duplicates == 0 ? rows : String(localized: "\(rows), \(duplicates) already in Delime")
    }
}

/// One row: what it is, its state (needs a fix with the reason, already in Delime, to import) and a skip switch.
private struct ImportRowView: View {
    let entry: PlannedEntry
    @Binding var included: Set<Int>
    @Binding var suggested: [Int: String]
    let edit: (CSVLine) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Button {
                edit(entry.line)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Spacing.s)
                    Text(verbatim: amountText).monospacedDigit()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            if let fix = entry.fix {
                Label(ImportMessages.text(fix, line: entry.line), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(CategoryPalette.fill(0))
            } else {
                if let suggestion = suggested[entry.id] {
                    HStack {
                        Text("Category: \(suggestion)").font(.subheadline)
                        Spacer()
                        Button("Keep as Other") { suggested[entry.id] = nil }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                    }
                }
                Toggle(isOn: binding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Import").font(.subheadline)
                        if entry.isDuplicate {
                            Text("Already in Delime").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var binding: Binding<Bool> {
        Binding(get: { included.contains(entry.id) }, set: { on in
            if on { included.insert(entry.id) } else { included.remove(entry.id) }
        })
    }

    private var title: String {
        switch entry.entry {
        case .purchase(let p)?: p.name.isEmpty ? p.category : p.name
        case .payment(let p)?: String(localized: "\(p.from) paid \(p.to)")
        case nil: entry.line.name.isEmpty ? entry.line.kind : entry.line.name
        }
    }

    private var subtitle: String {
        let date = entry.entry?.date.formatted(date: .abbreviated, time: .shortened) ?? entry.line.date
        return String(localized: "Row \(entry.id + 1) · \(date)")
    }

    private var amountText: String {
        switch entry.entry {
        case .purchase(let p)?: p.amount.formatted()
        case .payment(let p)?: p.amount.formatted()
        case nil: [entry.line.amount, entry.line.currency].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }
}

enum ImportMessages {
    static func text(_ fix: FixReason, line: CSVLine? = nil) -> String {
        if case .tooManyDigits(let currency) = fix, let amount = line?.amount, currency == "MKD" {
            return String(localized: "\(amount): MKD amounts are whole denars")
        }
        return switch fix {
        case .missingTrip: String(localized: "No trip name")
        case .unknownKind(let kind): String(localized: "Unknown kind “\(kind)”. Choose Purchase or Payment.")
        case .unreadableDate: String(localized: "The date can’t be read")
        case .unreadableCurrency: String(localized: "The currency can’t be read")
        case .unreadableAmount: String(localized: "The amount can’t be read")
        case .tooManyDigits(let currency): currency == "MKD"
            ? String(localized: "MKD amounts are whole denars")
            : String(localized: "Too many decimals for \(currency)")
        case .unreadableRate: String(localized: "The rate can’t be read")
        case .missingRate(let currency): String(localized: "No rate for \(currency); add one here or in Settings")
        case .unreadablePayers: String(localized: "Paid by: check the amounts")
        case .unreadableSplit: String(localized: "Split: check the numbers")
        case .payersDontAddUp(let difference): difference.minorUnits < 0
            ? String(localized: "Paid by: \(MoneyText.string(-difference)) left to assign")
            : String(localized: "Paid by: \(MoneyText.string(difference)) over")
        case .splitDoesntAddUp(let difference): difference.minorUnits < 0
            ? String(localized: "Split: \(MoneyText.string(-difference)) left to assign")
            : String(localized: "Split: \(MoneyText.string(difference)) over")
        case .settlementPeople: String(localized: "A payment needs one payer and one receiver")
        }
    }
}

/// Edits one row's cells; the preview re-reads it on Save. Save waits until the row reads.
private struct ImportRowEditor: View {
    @State var line: CSVLine
    let reason: (CSVLine) -> FixReason?
    let tripCurrency: (CSVLine) -> String?
    let onSave: (CSVLine) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let fix = reason(line)
        let trip = tripCurrency(line)
        NavigationStack {
            Form {
                Section {
                    if let fix {
                        Label(ImportMessages.text(fix, line: line), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(CategoryPalette.fill(0))
                    } else {
                        Label("This row can be imported", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(CategoryPalette.fill(4))
                    }
                }
                Section {
                    Picker("Kind", selection: $line.kind) {
                        Text("Purchase").tag("purchase")
                        Text("Payment").tag("settlement")
                        if !["purchase", "settlement"].contains(line.normalizedKind) { Text(verbatim: line.kind).tag(line.kind) }
                    }
                    field("Trip", $line.trip)
                    field("Date", $line.date, prompt: "2026-09-09 12:20")
                    if line.normalizedKind != "settlement" {
                        field("Name", $line.name)
                        field("Category", $line.category, prompt: "Other")
                    }
                }
                Section {
                    field("Amount", decimal($line.amount), prompt: "90.00", keyboard: .decimalPad)
                    field("Currency", $line.currency, prompt: "EUR")
                    if needsRate(fix, trip: trip) {
                        let label = trip.map { String(localized: "1 \(line.currency.uppercased()) in \($0)") } ?? String(localized: "Rate")
                        field(LocalizedStringKey(label), decimal($line.rate), prompt: "Rate", keyboard: .decimalPad)
                    }
                } footer: {
                    Text("Amounts use a dot for decimals.")
                }
                Section {
                    field("Paid by", $line.paidBy, prompt: "Ana=20.00; Marko=10.00")
                    field(line.normalizedKind == "settlement" ? "Paid to" : "Split", $line.split, prompt: "Ana; Marko")
                } footer: {
                    Text("Names with amounts (Ana=20.00), or names alone for an equal split.")
                }
                Section {
                    field("Note", $line.note)
                }
            }
            .navigationTitle("Row \(line.id + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(line)
                        dismiss()
                    }
                    .disabled(fix != nil)
                }
            }
        }
    }

    /// The rate only matters when the currency differs from the trip's, or when it's what's wrong.
    private func needsRate(_ fix: FixReason?, trip: String?) -> Bool {
        switch fix {
        case .missingRate?, .unreadableRate?: return true
        default: return !line.rate.isEmpty || (trip.map { $0 != line.currency.uppercased() } ?? false)
        }
    }

    /// The comma-decimal keypad types ","; the file format wants ".".
    private func decimal(_ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { text.wrappedValue = $0.replacingOccurrences(of: ",", with: ".") })
    }

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, prompt: String? = nil, keyboard: UIKeyboardType = .default) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: prompt.map { Text(verbatim: $0) }, axis: .vertical)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }
}

private struct ImportDoneView: View {
    let summary: Ledger.ImportSummary
    let done: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(inflected("^[\(summary.purchases) purchase](inflect: true) and ^[\(summary.payments) payment](inflect: true) imported"),
                  systemImage: "checkmark.circle.fill")
        } description: {
            Text(inflected("Into ^[\(summary.trips) trip](inflect: true)"))
        } actions: {
            Button(action: done) { ProminentLabel("Done") }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
        .background(Color(.systemGroupedBackground))
    }
}
