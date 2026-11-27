import DelimeCore
import Foundation
import SwiftData

/// Category writes (SPEC §5.3). Built-ins can be renamed, recoloured and archived, not deleted
/// (they come back by key on launch); Other is the fallback and stays active.
extension Ledger {
    func isCategoryNameTaken(_ name: String, excluding id: UUID? = nil) -> Bool {
        let key = DelimeCSV.key(name)
        return categories(includingArchived: true).contains { $0.id != id && DelimeCSV.key($0.name) == key }
    }

    @discardableResult
    func addCategory(name: String, symbol: String, colorIndex: Int) throws -> Category {
        guard !isCategoryNameTaken(name) else { throw LedgerError.duplicateName }
        let category = Category(name: name.trimmed, symbol: symbol, colorIndex: colorIndex,
                                sortIndex: (categories(includingArchived: true).map(\.sortIndex).max() ?? -1) + 1)
        context.insert(category)
        try save()
        return category
    }

    func updateCategory(_ category: Category, name: String, symbol: String, colorIndex: Int) throws {
        guard !isCategoryNameTaken(name, excluding: category.id) else { throw LedgerError.duplicateName }
        category.name = name.trimmed
        category.symbol = symbol
        category.colorIndex = colorIndex
        try save()
    }

    func setArchived(_ category: Category, _ archived: Bool) throws {
        guard !(archived && category.builtIn == .other) else { return }
        category.isArchived = archived
        try save()
    }

    /// Saves the order shown (active categories; archived ones keep their place after them).
    func reorderCategories(_ ordered: [Category]) throws {
        for (index, category) in ordered.enumerated() { category.sortIndex = index }
        try save()
    }

    struct CategorySnapshot {
        let id: UUID, name: String, symbol: String, colorIndex: Int, sortIndex: Int, isArchived: Bool, builtInKey: String?
        let purchaseIDs: [UUID]
    }

    /// Moves the category's purchases to `destination` (Other when nil), then deletes it.
    func deleteCategory(_ category: Category, movingTo destination: Category?) throws -> CategorySnapshot? {
        guard category.builtIn == nil else { return nil }
        let target = destination ?? self.category(.other)
        let snapshot = CategorySnapshot(id: category.id, name: category.name, symbol: category.symbol, colorIndex: category.colorIndex,
                                        sortIndex: category.sortIndex, isArchived: category.isArchived, builtInKey: category.builtInKey,
                                        purchaseIDs: category.purchases.map(\.id))
        for purchase in category.purchases { purchase.category = target }
        context.delete(category)
        try save()
        return snapshot
    }

    /// Undo: the category comes back with its purchases.
    func restore(_ snapshot: CategorySnapshot) throws {
        let category = Category(id: snapshot.id, name: snapshot.name, symbol: snapshot.symbol, colorIndex: snapshot.colorIndex,
                                sortIndex: snapshot.sortIndex, isArchived: snapshot.isArchived, builtInKey: snapshot.builtInKey)
        context.insert(category)
        let ids = snapshot.purchaseIDs
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        for purchase in purchases { purchase.category = category }
        try save()
    }
}
