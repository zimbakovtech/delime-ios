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
    @State private var query = ""
    @State private var deletions = 0

    var body: some View {
        let days = PurchaseDay.groups(trip.purchases.filter { $0.matches(query, in: trip) })
        List {
            if query.isEmpty { TripSummarySection(trip: trip) }
            ForEach(days) { day in
                Section {
                    ForEach(day.purchases) { purchase in
                        Button {
                            router.sheet = .purchase(trip: trip.id, purchase: purchase.id)
                        } label: {
                            PurchaseRow(purchase: purchase, trip: trip)
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(purchase) }
                        }
                    }
                } header: {
                    DayHeader(day: day.day, total: day.total(currency: trip.currencyCode))
                }
            }
            if !query.isEmpty, days.isEmpty {
                ContentUnavailableView.search(text: query).listRowBackground(Color.clear)
            } else if trip.purchases.isEmpty, !trip.people.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No purchases yet", systemImage: "cart")
                    } description: {
                        Text("Tap + to add what was bought and who paid.")
                    }
                }
            }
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
        // In the navigation bar, so the bottom stays free for the add button.
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Name, note, category or person"))
        .contentMargins(.bottom, trip.people.isEmpty ? 0 : 80, for: .scrollContent)
        .overlay(alignment: .bottomTrailing) {
            if !trip.people.isEmpty {
                FloatingAddButton(scan: { router.sheet = .scan(trip: trip.id) }) {
                    router.sheet = .purchase(trip: trip.id, purchase: nil)
                }
                    .padding(.trailing, Spacing.l)
                    .padding(.bottom, Spacing.s)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: deletions)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .deleteTripDialog($tripToDelete) { router.path = [] }
        .saveErrorAlert(isPresented: $saveFailed)
    }

    private func delete(_ purchase: Purchase) {
        let ledger = Ledger(context: context)
        do {
            let name = purchase.displayName
            if let snapshot = try ledger.deletePurchase(purchase) {
                deletions += 1
                router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(name)")) { try ledger.restore(snapshot) }
            }
        } catch {
            saveFailed = true
        }
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Edit trip", systemImage: "pencil") { router.sheet = .tripEditor(trip.id) }
            NavigationLink(value: Destination.people(trip.id)) { Label("People", systemImage: "person.2") }
            ShareLink(item: CSVExportFile(trips: [trip], single: true), preview: SharePreview(DelimeCSV.fileName(trip: trip.name))) {
                Label("Export CSV", systemImage: "square.and.arrow.up")
            }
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
            // Payments alone (all purchases deleted) still need a way to Settle up and History.
            if !trip.purchases.isEmpty || !trip.payments.isEmpty {
                NavigationLink(value: Destination.settle(trip.id)) { hero }
            }
            LabeledContent("Total spent") {
                AmountWithHome(money: trip.total).foregroundStyle(.primary)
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
                planLines.padding(.top, Spacing.s)
            }
            .padding(.vertical, Spacing.xs)
            .accessibilityElement(children: .combine)
        }
    }

    /// Who pays whom, so the answer is on the trip without opening Settle up: three lines at most.
    /// At accessibility sizes, where each line takes three, the number of payments.
    @ViewBuilder private var planLines: some View {
        let plan = trip.plan
        if typeSize.isAccessibilitySize {
            Text(inflected("^[\(plan.count) payment](inflect: true) to settle up")).font(.subheadline)
        } else {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ForEach(plan.prefix(3), id: \.self) { transfer in
                    let amount = MoneyText.string(Money(minorUnits: transfer.amountMinor, currency: trip.currencyCode))
                    Text("\(trip.person(transfer.from)?.name ?? "") pays \(trip.person(transfer.to)?.name ?? "") \(Text(amount).monospacedDigit())")
                }
                if plan.count > 3 {
                    Text("and \(plan.count - 3) more").foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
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
