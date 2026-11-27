import SwiftUI

struct RootView: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        VStack(spacing: 0) {
            if DelimeContainer.loadFailed { StoreErrorBanner() }
            NavigationStack(path: $router.path) {
                TripsView().withDestinations()
            }
            .undoToast($router.undo)
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .settings: SettingsSheet()
            case .tripEditor(let id): TripEditorSheet(tripID: id)
            case .purchase(let trip, let purchase): PurchaseEditorSheet(tripID: trip, purchaseID: purchase)
            case .importFile(let url): ImportSheet(url: url)
            case .scan(let trip): ScanFlowSheet(tripID: trip)
            }
        }
        .lockGate()
        .fullScreenCover(item: $router.cover) { cover in
            switch cover {
            case .receipts(let names): ReceiptViewer(item: ReceiptViewerItem(fileNames: names, index: 0))
            }
        }
    }
}

private struct StoreErrorBanner: View {
    var body: some View {
        Label {
            Text("Delime couldn’t open its data. Changes won’t be saved. Restart the app.")
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(CategoryPalette.fill(0))
        }
        .font(.subheadline)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .background(Color(.secondarySystemBackground))
        .accessibilityElement(children: .combine)
    }
}

/// Settings is a sheet with its own stack, opened from the Trips toolbar.
struct SettingsSheet: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.settingsPath) {
            SettingsView().withDestinations()
        }
        .undoToast($router.undo)
    }
}

extension View {
    func withDestinations() -> some View {
        navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
    }
}

struct DestinationView: View {
    let destination: Destination

    var body: some View {
        switch destination {
        case .trip(let id): TripScreen(tripID: id)
        case .people(let id): PeopleView(tripID: id)
        case .person(let trip, let person): PersonView(tripID: trip, personID: person)
        case .settle(let id): SettleUpView(tripID: id)
        case .categories: CategoriesView()
        case .exchangeRates: ExchangeRatesView()
        case .backup: BackupView()
        case .debugMenu:
            #if DEBUG
            DebugMenuView()
            #else
            EmptyView()
            #endif
        }
    }
}


