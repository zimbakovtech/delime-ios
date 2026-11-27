import DelimeCore
import SwiftData
import SwiftUI

/// New trip or Edit trip (SPEC §5.1). Typed input survives a swipe-dismiss as a draft; Cancel discards it.
struct TripEditorSheet: View {
    let tripID: UUID?
    @Query private var trips: [Trip]

    init(tripID: UUID?) {
        self.tripID = tripID
        let id = tripID ?? UUID()
        _trips = Query(filter: #Predicate<Trip> { $0.id == id })
    }

    var body: some View {
        TripEditorForm(trip: trips.first, tripID: tripID)
    }
}

private struct TripEditorForm: View {
    let tripID: UUID?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @Query private var allPeople: [Person]
    @Query(sort: \Trip.updatedAt, order: .reverse) private var allTrips: [Trip]
    @State private var draft: TripEditorDraft
    @State private var initial: TripEditorDraft
    @State private var picksCurrency = false
    @State private var saveFailed = false
    @State private var saved = false
    @State private var saves = 0
    private let trip: Trip?

    init(trip: Trip?, tripID: UUID?) {
        self.tripID = tripID
        self.trip = trip
        let start: TripEditorDraft
        if let trip {
            start = TripEditorDraft(
                trip: .init(name: trip.name, type: trip.type, currencyCode: trip.currencyCode, startDate: trip.startDate,
                            endDate: trip.endDate, colorIndex: trip.colorIndex),
                hasDates: trip.startDate != nil || trip.endDate != nil
            )
        } else {
            start = TripEditorDraft(trip: .init(colorIndex: Int.random(in: 0..<CategoryPalette.count)))
        }
        _initial = State(initialValue: start)
        _draft = State(initialValue: Drafts.shared.trips[Self.key(tripID)] ?? start)
    }

    private static func key(_ id: UUID?) -> String { id?.uuidString ?? "new" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.trip.name, prompt: Text("Trip name"), axis: .vertical)
                        .lineLimit(1...3)
                        .textInputAutocapitalization(.words)
                    Picker("Type", selection: $draft.trip.type) {
                        ForEach(TripType.allCases, id: \.self) { type in
                            Label { Text(type.title) } icon: { Image(systemName: type.symbol) }.tag(type)
                        }
                    }
                }
                // People right after the name: a trip can't take a purchase without them.
                if trip == nil { peopleSection }
                currencySection
                Section {
                    Toggle("Dates", isOn: $draft.hasDates.animation(.snappy))
                    if draft.hasDates {
                        DatePicker("Start", selection: startDate, displayedComponents: .date)
                        DatePicker("End", selection: endDate, in: startDate.wrappedValue..., displayedComponents: .date)
                    }
                }
                Section("Colour") {
                    PaletteColorPicker(selection: $draft.trip.colorIndex)
                }
            }
            .navigationTitle(trip == nil ? "New trip" : "Edit trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Drafts.shared.trips[Self.key(tripID)] = nil
                        saved = true
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(draft.trip.name.trimmed.isEmpty)
                }
            }
            .sheet(isPresented: $picksCurrency) {
                CurrencyPicker(selection: $draft.trip.currencyCode,
                               suggested: [Settings.lastTripCurrency, Settings.homeCurrency, "EUR"] + Settings.recentCurrencies)
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: saves)
            .onDisappear {
                // Swiped away: keep what was typed for next time.
                if !saved { Drafts.shared.trips[Self.key(tripID)] = draft == initial ? nil : draft }
            }
        }
    }

    @ViewBuilder private var currencySection: some View {
        Section {
            if trip?.currencyIsLocked == true {
                LabeledContent("Currency") {
                    Label { Text(verbatim: trip?.currencyCode ?? draft.trip.currencyCode) } icon: { Image(systemName: "lock.fill") }
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    picksCurrency = true
                } label: {
                    LabeledContent("Currency") {
                        HStack(spacing: Spacing.s) {
                            Text(verbatim: draft.trip.currencyCode).foregroundStyle(.secondary)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(.rect)
                }
                .tint(.primary)
            }
        } footer: {
            if trip?.currencyIsLocked == true {
                Text("The currency can’t change once the trip has purchases or payments.")
            } else {
                Text("Balances and the settle-up plan are in this currency. Each purchase can be in any currency.")
            }
        }
    }

    @ViewBuilder private var peopleSection: some View {
        Section {
            // The usual group in one tap.
            let groups = allTrips.filter { !$0.people.isEmpty }.prefix(3)
            if !groups.isEmpty {
                Menu {
                    ForEach(groups) { group in
                        Button {
                            for person in group.sortedPeople { addPerson(person.name) }
                        } label: {
                            Text(group.name)
                            Text(group.sortedPeople.map(\.name).formatted(.list(type: .and)))
                        }
                    }
                } label: {
                    Label("Same people as…", systemImage: "person.2")
                }
            }
            ForEach(draft.people, id: \.self) { name in
                Text(name)
            }
            .onDelete { draft.people.remove(atOffsets: $0) }
            TextField("Add person", text: $draft.newPerson, axis: .vertical)
                .lineLimit(1...3)
                .textInputAutocapitalization(.words)
                .submitLabel(.next)
                .onSubmit { addPerson(draft.newPerson) }
        } header: {
            Text("People")
        } footer: {
            Text("You can add more people later.")
        }
        if !suggestions.isEmpty {
            Section("From other trips") {
                ForEach(suggestions, id: \.self) { name in
                    Button {
                        addPerson(name)
                    } label: {
                        Label(name, systemImage: "plus.circle")
                    }
                }
            }
        }
    }

    /// Names from other trips not added yet, most used first, filtered by what's typed.
    private var suggestions: [String] {
        PersonNames.suggestions(from: allPeople, excluding: Set(draft.people.map(DelimeCSV.key)), typed: draft.newPerson)
    }

    private func addPerson(_ name: String) {
        let name = name.trimmed
        guard !name.isEmpty, !draft.people.contains(where: { DelimeCSV.key($0) == DelimeCSV.key(name) }) else { return }
        draft.people.append(name)
        draft.newPerson = ""
    }

    private var startDate: Binding<Date> {
        Binding(get: { draft.trip.startDate ?? .now }, set: { draft.trip.startDate = Self.noon($0) })
    }

    private var endDate: Binding<Date> {
        Binding(get: { max(draft.trip.endDate ?? draft.trip.startDate ?? .now, draft.trip.startDate ?? .distantPast) },
                set: { draft.trip.endDate = Self.noon($0) })
    }

    /// Days are kept at local noon, away from day boundaries.
    private static func noon(_ date: Date) -> Date {
        Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
    }

    private func save() {
        var tripDraft = draft.trip
        if draft.hasDates {
            tripDraft.startDate = Self.noon(tripDraft.startDate ?? .now)
            tripDraft.endDate = Self.noon(max(tripDraft.endDate ?? tripDraft.startDate ?? .now, tripDraft.startDate ?? .now))
        } else {
            tripDraft.startDate = nil
            tripDraft.endDate = nil
        }
        let ledger = Ledger(context: context)
        do {
            if let trip {
                try ledger.updateTrip(trip, with: tripDraft)
            } else {
                let created = try ledger.addTrip(tripDraft, people: draft.people + [draft.newPerson])
                router.path = [.trip(created.id)]
            }
            Drafts.shared.trips[Self.key(tripID)] = nil
            saved = true
            saves += 1
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}

#if DEBUG
#Preview("New") {
    TripEditorSheet(tripID: nil)
        .modelContainer(PreviewData.container)
        .environment(Router.shared)
}
#endif
