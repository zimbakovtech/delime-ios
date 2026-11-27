import DelimeCore
import SwiftData
import SwiftUI

/// The home screen: active trips by most recently changed, then Archived (SPEC §5.1).
struct TripsView: View {
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.updatedAt, order: .reverse) private var trips: [Trip]
    @State private var tripToDelete: Trip?
    @State private var saveFailed = false
    @State private var archives = 0

    var body: some View {
        List {
            Section {
                ForEach(trips.filter { !$0.isArchived }) { row($0) }
            }
            let archived = trips.filter(\.isArchived)
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { row($0) }
                }
            }
        }
        .overlay {
            // Scrolls, so the actions stay reachable at the largest text sizes.
            if trips.isEmpty {
                GeometryReader { proxy in
                    ScrollView {
                        emptyState.frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                }
                .background(Color(.systemGroupedBackground))
            }
        }
        .navigationTitle("Trips")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { router.sheet = .settings }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New trip", systemImage: "plus") { router.sheet = .tripEditor(nil) }
            }
        }
        .deleteTripDialog($tripToDelete)
        .saveErrorAlert(isPresented: $saveFailed)
        .sensoryFeedback(.success, trigger: archives)
    }

    private func row(_ trip: Trip) -> some View {
        NavigationLink(value: Destination.trip(trip.id)) {
            TripRow(trip: trip)
        }
        .swipeActions(edge: .trailing) {
            Button(trip.isArchived ? "Unarchive" : "Archive", systemImage: trip.isArchived ? "tray.and.arrow.up" : "archivebox") {
                setArchived(trip, !trip.isArchived)
            }
            .tint(.indigo)
        }
        .contextMenu {
            Button("Edit trip", systemImage: "pencil") { router.sheet = .tripEditor(trip.id) }
            Button(trip.isArchived ? "Unarchive" : "Archive", systemImage: trip.isArchived ? "tray.and.arrow.up" : "archivebox") {
                setArchived(trip, !trip.isArchived)
            }
            Button("Delete trip", systemImage: "trash", role: .destructive) { tripToDelete = trip }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Start your first trip", systemImage: "suitcase.fill")
        } description: {
            Text("Add one, or bring trips in from a CSV file or a backup.")
        } actions: {
            VStack(spacing: Spacing.m) {
                Button {
                    router.sheet = .tripEditor(nil)
                } label: {
                    ProminentLabel("New trip")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                Button("Import CSV") { router.sheet = .importFile(nil) }
                    .frame(minHeight: 44)
                Button("Restore from backup") { router.open(.backup) }
                    .frame(minHeight: 44)
            }
        }
    }

    private func setArchived(_ trip: Trip, _ archived: Bool) {
        let ledger = Ledger(context: context)
        do {
            try ledger.setArchived(trip, archived)
            archives += 1
            let id = trip.id
            router.undo = UndoItem(id: UUID(), message: archived ? String(localized: "Archived · \(trip.name)") : String(localized: "Unarchived · \(trip.name)")) {
                if let trip = ledger.trip(id) { try ledger.setArchived(trip, !archived) }
            }
        } catch {
            saveFailed = true
        }
    }
}

/// Colour and type symbol, name and total, then dates and people and what's left to settle.
struct TripRow: View {
    let trip: Trip
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: Spacing.m) {
            CategoryBadge(symbol: trip.type.symbol, colorIndex: trip.colorIndex)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.name)
                    settle.font(.subheadline)
                    ForEach(details, id: \.self) { Text($0) }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.name)
                    // One line while it fits, else broken between the parts, never inside one.
                    ViewThatFits(in: .horizontal) {
                        Text(details.joined(separator: " · ")).lineLimit(1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(details.dropLast().joined(separator: " · ")).lineLimit(1)
                            if let last = details.last, details.count > 1 { Text(last) }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(details, id: \.self) { Text($0) }
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: Spacing.s)
                // What's left to settle always in the same place, the trip screen's first number.
                VStack(alignment: .trailing, spacing: 2) {
                    let toSettle = trip.toSettle
                    if toSettle.isZero {
                        Text("Settled").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        MoneyText(toSettle)
                        Text("to settle").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// "22–26 Nov 2026", "4 people", "852,90 € spent".
    private var details: [String] {
        let people = inflected("^[\(trip.people.count) person](inflect: true)")
        let spent = trip.purchases.isEmpty ? nil : String(localized: "\(MoneyText.string(trip.total)) spent")
        return [trip.datesText, people, spent].compactMap { $0 }
    }

    @ViewBuilder private var settle: some View {
        let toSettle = trip.toSettle
        if toSettle.isZero {
            Text("Settled").foregroundStyle(.secondary)
        } else {
            Text("\(Text(MoneyText.string(toSettle)).monospacedDigit()) to settle")
        }
    }
}

extension View {
    /// Deleting a trip asks first (SPEC §5.1): it removes its purchases, payments and photos.
    func deleteTripDialog(_ trip: Binding<Trip?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(DeleteTripDialog(trip: trip, onDelete: onDelete))
    }
}

private struct DeleteTripDialog: ViewModifier {
    @Binding var trip: Trip?
    let onDelete: () -> Void
    @Environment(\.modelContext) private var context
    @State private var failed = false
    @State private var deletions = 0

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                trip.map { String(localized: "Delete “\($0.name)”?") } ?? "",
                isPresented: Binding(get: { trip != nil }, set: { if !$0 { trip = nil } }),
                titleVisibility: .visible,
                presenting: trip
            ) { trip in
                Button("Delete trip", role: .destructive) {
                    do {
                        try Ledger(context: context).deleteTrip(trip)
                        deletions += 1
                        onDelete()
                    } catch {
                        failed = true
                    }
                }
            } message: { trip in
                Text("This deletes ^[\(trip.purchases.count) purchase](inflect: true), ^[\(trip.payments.count) payment](inflect: true) and their receipt photos. It can’t be undone.")
            }
            .saveErrorAlert(isPresented: $failed)
            .sensoryFeedback(.impact(weight: .light), trigger: deletions)
    }
}

#if DEBUG
#Preview {
    NavigationStack { TripsView() }
        .modelContainer(PreviewData.container)
        .environment(Router.shared)
}
#endif
