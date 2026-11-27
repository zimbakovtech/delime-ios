import DelimeCore
import SwiftData
import SwiftUI

/// Settings → Categories (SPEC §5.3): reorder, archive, add, edit, delete (moving purchases).
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Query(sort: \Category.sortIndex) private var categories: [Category]
    @State private var editing: CategoryEditorItem?
    @State private var moving: Category?
    @State private var saveFailed = false

    var body: some View {
        let active = categories.filter { !$0.isArchived }
        let archived = categories.filter(\.isArchived)
        List {
            Section {
                ForEach(active) { row($0) }
                    .onMove { move(active, from: $0, to: $1) }
            } footer: {
                Text("Categories are shared by all trips. Tap Edit to reorder them.")
            }
            if !archived.isEmpty {
                Section {
                    ForEach(archived) { row($0) }
                } header: {
                    Text("Archived")
                } footer: {
                    Text("Archived categories keep their purchases and don’t show when you add a purchase.")
                }
            }
        }
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New category", systemImage: "plus") { editing = CategoryEditorItem(category: nil) }
            }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .sheet(item: $editing) { item in CategoryEditorSheet(category: item.category, newColor: Self.leastUsedColor(categories)) }
        .sheet(item: $moving) { CategoryMoveSheet(category: $0) }
        .saveErrorAlert(isPresented: $saveFailed)
        .onAppear {
            #if DEBUG
            if DebugLaunch.route == "newCategory" { editing = CategoryEditorItem(category: nil) }
            if DebugLaunch.state == "categoryMove" { moving = categories.first { $0.name == "Souvenirs" } }
            #endif
        }
    }

    /// New categories start at the palette colour active categories use least.
    static func leastUsedColor(_ categories: [Category]) -> Int {
        var counts = Array(repeating: 0, count: CategoryPalette.count)
        for category in categories where !category.isArchived { counts[(category.colorIndex % CategoryPalette.count + CategoryPalette.count) % CategoryPalette.count] += 1 }
        return counts.indices.min { counts[$0] != counts[$1] ? counts[$0] < counts[$1] : $0 < $1 } ?? 0
    }

    private func row(_ category: Category) -> some View {
        Button {
            editing = CategoryEditorItem(category: category)
        } label: {
            HStack(spacing: Spacing.m) {
                CategoryBadge(symbol: category.symbol, colorIndex: category.colorIndex)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.name)
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    Text(category.purchases.isEmpty ? String(localized: "No purchases") : inflected("^[\(category.purchases.count) purchase](inflect: true)"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .swipeActions {
            if category.builtIn == nil {
                Button("Delete", systemImage: "trash", role: .destructive) { delete(category) }
            }
            if category.builtIn != .other {
                Button(category.isArchived ? "Unarchive" : "Archive", systemImage: category.isArchived ? "tray.and.arrow.up" : "archivebox") {
                    archive(category, !category.isArchived)
                }
                .tint(.indigo)
            }
        }
    }

    private func move(_ active: [Category], from source: IndexSet, to destination: Int) {
        var ordered = active
        ordered.move(fromOffsets: source, toOffset: destination)
        do { try Ledger(context: context).reorderCategories(ordered + categories.filter(\.isArchived)) } catch { saveFailed = true }
    }

    private func archive(_ category: Category, _ archived: Bool) {
        let ledger = Ledger(context: context)
        do {
            try ledger.setArchived(category, archived)
            router.undo = UndoItem(id: UUID(), message: archived ? String(localized: "Archived · \(category.name)") : String(localized: "Unarchived · \(category.name)")) {
                try ledger.setArchived(category, !archived)
            }
        } catch {
            saveFailed = true
        }
    }

    private func delete(_ category: Category) {
        guard category.purchases.isEmpty else { return moving = category }
        let ledger = Ledger(context: context)
        do {
            let name = category.name
            if let snapshot = try ledger.deleteCategory(category, movingTo: nil) {
                router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(name)")) { try ledger.restore(snapshot) }
            }
        } catch {
            saveFailed = true
        }
    }
}

struct CategoryEditorItem: Identifiable {
    let id = UUID()
    let category: Category?
}

/// New or edit category: name, symbol and colour. Swipe-dismiss is held while there are changes.
struct CategoryEditorSheet: View {
    let category: Category?
    var onCreate: ((Category) -> Void)?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var symbol: String
    @State private var colorIndex: Int
    @State private var duplicate = false
    @State private var saveFailed = false
    @State private var saves = 0

    private let startColor: Int

    init(category: Category?, newColor: Int = 7, onCreate: ((Category) -> Void)? = nil) {
        self.category = category
        self.onCreate = onCreate
        startColor = category?.colorIndex ?? newColor
        _name = State(initialValue: category?.name ?? "")
        _symbol = State(initialValue: category?.symbol ?? BuiltInCategory.customSymbol)
        _colorIndex = State(initialValue: category?.colorIndex ?? newColor)
    }

    private var changed: Bool {
        name != (category?.name ?? "") || symbol != (category?.symbol ?? BuiltInCategory.customSymbol) || colorIndex != startColor
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        CategoryBadge(symbol: symbol, colorIndex: colorIndex, size: .large)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Name", text: $name, prompt: Text("Name"))
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .onSubmit { if !name.trimmed.isEmpty { save() } }
                    NavigationLink {
                        SymbolPicker(selection: $symbol, colorIndex: colorIndex)
                    } label: {
                        LabeledContent("Symbol") {
                            Image(systemName: symbol).foregroundStyle(CategoryPalette.fill(colorIndex))
                        }
                    }
                }
                Section("Colour") {
                    PaletteColorPicker(selection: $colorIndex)
                }
            }
            .navigationTitle(category == nil ? "New category" : "Edit category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmed.isEmpty)
                }
            }
            .interactiveDismissDisabled(changed)
            .alert("That name is taken", isPresented: $duplicate) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Another category already has that name.")
            }
            .saveErrorAlert(isPresented: $saveFailed)
            .sensoryFeedback(.success, trigger: saves)
        }
    }

    private func save() {
        let ledger = Ledger(context: context)
        do {
            if let category {
                try ledger.updateCategory(category, name: name, symbol: symbol, colorIndex: colorIndex)
            } else {
                let created = try ledger.addCategory(name: name, symbol: symbol, colorIndex: colorIndex)
                onCreate?(created)
            }
            saves += 1
            dismiss()
        } catch LedgerError.duplicateName {
            duplicate = true
        } catch {
            saveFailed = true
        }
    }
}

/// Deleting a category in use asks which category receives its purchases.
struct CategoryMoveSheet: View {
    let category: Category
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @Query(filter: #Predicate<Category> { !$0.isArchived }, sort: \Category.sortIndex) private var active: [Category]
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(active.filter { $0.id != category.id }) { destination in
                        Button {
                            delete(movingTo: destination)
                        } label: {
                            HStack(spacing: Spacing.m) {
                                CategoryBadge(symbol: destination.symbol, colorIndex: destination.colorIndex, size: .small)
                                Text(destination.name)
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("Move \(inflected("^[\(category.purchases.count) purchase](inflect: true)")) to")
                } footer: {
                    Text("Then “\(category.name)” is deleted. You can undo it.")
                }
            }
            .navigationTitle("Delete “\(category.name)”")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .saveErrorAlert(isPresented: $saveFailed)
        }
        .presentationDetents([.large])
    }

    private func delete(movingTo destination: Category) {
        let ledger = Ledger(context: context)
        do {
            let name = category.name
            if let snapshot = try ledger.deleteCategory(category, movingTo: destination) {
                router.undo = UndoItem(id: UUID(), message: String(localized: "Deleted · \(name)")) { try ledger.restore(snapshot) }
            }
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
