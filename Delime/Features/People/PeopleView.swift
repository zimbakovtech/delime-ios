import DelimeCore
import SwiftData
import SwiftUI

/// A trip's people (SPEC §5.2): add with suggestions from other trips, rename and recolour,
/// delete with undo unless they're in a purchase or payment.
struct PeopleView: View {
    let tripID: UUID
    @Query private var trips: [Trip]

    init(tripID: UUID) {
        self.tripID = tripID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
    }

    var body: some View {
        if let trip = trips.first {
            PeopleList(trip: trip)
        } else {
            ContentUnavailableView("This trip was deleted", systemImage: "suitcase")
        }
    }
}

private struct PeopleList: View {
    let trip: Trip
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Query private var allPeople: [Person]
    @State private var newName = ""
    @State private var editing: Person?
    @State private var blocked: Blocked?
    @State private var duplicate = false
    @State private var saveFailed = false
    @State private var adds = 0
    @State private var deletions = 0
    @FocusState private var addFocused: Bool

    struct Blocked: Identifiable {
        let id = UUID()
        let name: String
        let uses: [String]
    }

    var body: some View {
        // Counted once per redraw, not once per person (the field redraws on every keystroke).
        let counts = trip.purchases.reduce(into: [UUID: Int]()) { counts, purchase in
            for id in purchase.personIDs { counts[id, default: 0] += 1 }
        }
        List {
            if !trip.people.isEmpty {
                Section {
                    ForEach(trip.sortedPeople) { person in
                        Button {
                            editing = person
                        } label: {
                            PersonRow(person: person, purchases: counts[person.id] ?? 0)
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(person) }
                        }
                    }
                }
            }
            Section {
                TextField("Add person", text: $newName, axis: .vertical)
                    .lineLimit(1...3)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($addFocused)
                    .onSubmit { add(newName) }
            } footer: {
                if trip.people.isEmpty {
                    Text("Add everyone who shares costs on this trip.")
                }
            }
            if !suggestions.isEmpty {
                Section("From other trips") {
                    ForEach(suggestions, id: \.self) { name in
                        Button {
                            add(name)
                        } label: {
                            Label(name, systemImage: "plus.circle")
                        }
                    }
                }
            }
        }
        .navigationTitle("People")
        .sheet(item: $editing) { PersonEditorSheet(person: $0) }
        .alert(item: $blocked) { blocked in
            Alert(title: Text("\(blocked.name) can’t be deleted"), message: Text(Self.usesMessage(blocked)), dismissButton: .cancel(Text("OK")))
        }
        .alert("That name is taken", isPresented: $duplicate) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Someone on this trip already has that name.")
        }
        .saveErrorAlert(isPresented: $saveFailed)
        .sensoryFeedback(.success, trigger: adds)
        .sensoryFeedback(.impact(weight: .light), trigger: deletions)
    }

    /// Names from other trips not on this one, most used first, filtered by what's typed.
    private var suggestions: [String] {
        PersonNames.suggestions(from: allPeople.filter { $0.trip?.id != trip.id },
                                excluding: Set(trip.people.map { DelimeCSV.key($0.name) }), typed: newName)
    }

    private func add(_ name: String) {
        guard !name.trimmed.isEmpty else { return }
        do {
            try Ledger(context: context).addPerson(named: name, to: trip)
            newName = ""
            adds += 1
            addFocused = true
        } catch LedgerError.duplicateName {
            duplicate = true
        } catch {
            saveFailed = true
        }
    }

    private func delete(_ person: Person) {
        let ledger = Ledger(context: context)
        do {
            let name = person.name
            let snapshot = try ledger.deletePerson(person)
            deletions += 1
            router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(name)")) { try ledger.restore(snapshot) }
        } catch LedgerError.personInUse(let uses) {
            blocked = Blocked(name: person.name, uses: uses)
        } catch {
            saveFailed = true
        }
    }

    /// "Ana is in Gas, Dinner and 3 more purchases. Take Ana out of them first."
    static func usesMessage(_ blocked: Blocked) -> String {
        let payment = String(localized: "Payment")
        let purchases = blocked.uses.filter { $0 != payment }
        let payments = blocked.uses.count - purchases.count
        var parts: [String] = []
        if !purchases.isEmpty {
            let shown = purchases.prefix(3).map { "“\($0)”" }
            parts.append(purchases.count > 3
                ? String(localized: "\(shown.joined(separator: ", ")) and \(purchases.count - 3) more")
                : shown.formatted(.list(type: .and)))
        }
        if payments > 0 { parts.append(inflected("^[\(payments) recorded payment](inflect: true)")) }
        return String(localized: "\(blocked.name) is in \(parts.formatted(.list(type: .and))). Take \(blocked.name) out of them first.")
    }
}

private struct PersonRow: View {
    let person: Person
    let purchases: Int

    var body: some View {
        HStack(spacing: Spacing.m) {
            PersonAvatar(person)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Text(purchases == 0 ? String(localized: "No purchases yet") : inflected("In ^[\(purchases) purchase](inflect: true)"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Rename or change colour"))
    }
}

/// Rename and recolour. Swipe-dismiss is held while there are changes, so nothing typed is lost.
private struct PersonEditorSheet: View {
    let person: Person
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var colorIndex: Int
    @State private var duplicate = false
    @State private var saveFailed = false

    init(person: Person) {
        self.person = person
        _name = State(initialValue: person.name)
        _colorIndex = State(initialValue: person.colorIndex)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        PersonAvatar(name: name.isEmpty ? person.name : name, colorIndex: colorIndex, size: .large)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Name", text: $name).textInputAutocapitalization(.words)
                }
                Section("Colour") {
                    PaletteColorPicker(selection: $colorIndex)
                }
            }
            .navigationTitle("Edit person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmed.isEmpty)
                }
            }
            .interactiveDismissDisabled(name != person.name || colorIndex != person.colorIndex)
            .alert("That name is taken", isPresented: $duplicate) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Someone on this trip already has that name.")
            }
            .saveErrorAlert(isPresented: $saveFailed)
        }
        .presentationDetents([.large])
    }

    private func save() {
        do {
            try Ledger(context: context).updatePerson(person, name: name, colorIndex: colorIndex)
            dismiss()
        } catch LedgerError.duplicateName {
            duplicate = true
        } catch {
            saveFailed = true
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { PeopleView(tripID: PreviewData.trip?.id ?? UUID()) }
        .modelContainer(PreviewData.container)
        .environment(Router.shared)
}
#endif

/// Name suggestions for "Add person" in the trip editor and on People.
enum PersonNames {
    /// Names from `people`, most used first (ties: alphabetical), not in `excluding` (keys), starting with `typed`; at most 5.
    static func suggestions(from people: [Person], excluding: Set<String>, typed: String) -> [String] {
        let typed = DelimeCSV.key(typed)
        var counts: [String: (name: String, count: Int)] = [:]
        for person in people {
            let key = DelimeCSV.key(person.name)
            counts[key] = (counts[key]?.name ?? person.name, (counts[key]?.count ?? 0) + 1)
        }
        return counts.filter { !excluding.contains($0.key) && (typed.isEmpty || $0.key.hasPrefix(typed)) }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(5).map(\.value.name)
    }
}
