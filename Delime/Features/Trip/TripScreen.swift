import DelimeCore
import SwiftData
import SwiftUI

/// One trip: what's left to settle first, the total, the people, then purchases by day (SPEC §5.4).
struct TripScreen: View {
    let tripID: UUID
    @Query private var trips: [Trip]

    init(tripID: UUID) {
        self.tripID = tripID
        _trips = Query(filter: #Predicate<Trip> { $0.id == tripID })
    }

    var body: some View {
        if let trip = trips.first {
            TripContent(trip: trip)
        } else {
            ContentUnavailableView("This trip was deleted", systemImage: "suitcase")
        }
    }
}

private struct TripContent: View {
    let trip: Trip
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @State private var tripToDelete: Trip?
    @State private var saveFailed = false

    var body: some View {
        List {
            TripSummarySection(trip: trip)
            if trip.people.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Add the people on this trip", systemImage: "person.2")
                    } description: {
                        Text("Purchases are split between them.")
                    } actions: {
                        NavigationLink(value: Destination.people(trip.id)) { Text("Add people") }
                    }
                }
            }
        }
        .navigationTitle(trip.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .deleteTripDialog($tripToDelete) { router.path = [] }
        .saveErrorAlert(isPresented: $saveFailed)
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Edit trip", systemImage: "pencil") { router.sheet = .tripEditor(trip.id) }
            NavigationLink(value: Destination.people(trip.id)) { Label("People", systemImage: "person.2") }
            Button(trip.isArchived ? "Unarchive" : "Archive", systemImage: trip.isArchived ? "tray.and.arrow.up" : "archivebox") {
                do { try Ledger(context: context).setArchived(trip, !trip.isArchived) } catch { saveFailed = true }
            }
            Divider()
            Button("Delete trip", systemImage: "trash", role: .destructive) { tripToDelete = trip }
        }
    }
}

/// The amount to settle (read first), the total spent and the people.
struct TripSummarySection: View {
    let trip: Trip
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Section {
            if !trip.purchases.isEmpty {
                NavigationLink(value: Destination.settle(trip.id)) { hero }
            }
            LabeledContent("Total spent") {
                MoneyText(trip.total, showsHome: true).foregroundStyle(.primary)
            }
            NavigationLink(value: Destination.people(trip.id)) { people }
        }
    }

    @ViewBuilder private var hero: some View {
        let toSettle = trip.toSettle
        if toSettle.isZero {
            Label("Everyone is settled", systemImage: "checkmark.circle.fill")
                .font(.title3.weight(.semibold))
                .padding(.vertical, Spacing.xs)
        } else {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("To settle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                MoneyText(toSettle)
                    .font(.system(size: heroSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                HomeValueText(money: toSettle)
            }
            .padding(.vertical, Spacing.xs)
            .accessibilityElement(children: .combine)
        }
    }

    private var people: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            HStack(spacing: -Spacing.s) {
                ForEach(trip.sortedPeople.prefix(typeSize.isAccessibilitySize ? 3 : 5)) { person in
                    PersonAvatar(person, size: .small)
                        .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                }
            }
            .accessibilityHidden(true)
            Text("^[\(trip.people.count) person](inflect: true)")
        }
    }
}

/// The home-currency value of a trip amount on its own line ("5.166 ден"), or nothing.
struct HomeValueText: View {
    let money: Money
    @AppStorage(Settings.Key.showHomeCurrency) private var showHomeCurrency = true
    @AppStorage(Settings.Key.homeCurrency) private var homeCurrency = CurrencyInfo.defaultHome

    var body: some View {
        if showHomeCurrency, money.currency != homeCurrency, let home = Settings.rateTable.inHome(money) {
            MoneyText(home)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack { TripScreen(tripID: PreviewData.trip?.id ?? UUID()) }
        .modelContainer(PreviewData.container)
        .environment(Router.shared)
}
#endif
