import DelimeCore
import Foundation
import SwiftData

/// The category suggestion for a purchase name (SPEC §5.6): the owner's history, then the word
/// list, then the on-device model limited to the active category names. Used by the purchase
/// editor (debounced) and by Import's "Suggest categories".
@MainActor
struct CategorySuggester {
    let context: ModelContext
    var model: any CategoryModel = FoundationCategoryModel()
    var now: () -> Date = { .now }

    /// Without the model: history, then the word list. Fast enough to run per keystroke batch.
    func quickSuggestion(for name: String, history: [(name: String, category: UUID, date: Date)]? = nil) -> Category? {
        let categories = active
        guard !CategoryMatcher.normalize(name).isEmpty else { return nil }
        let history = history ?? self.history()
        if let id = CategoryMatcher.fromHistory(name, history: history, active: Set(categories.map(\.id)), now: now()),
           let match = categories.first(where: { $0.id == id }) {
            return match
        }
        if let builtIn = CategoryMatcher.fromWordList(name), let match = categories.first(where: { $0.builtInKey == builtIn.rawValue }) {
            return match
        }
        return nil
    }

    func suggestion(for name: String, history: [(name: String, category: UUID, date: Date)]? = nil) async -> Category? {
        if let quick = quickSuggestion(for: name, history: history) { return quick }
        return await modelSuggestion(for: name)
    }

    /// The on-device model only, after `quickSuggestion` found nothing.
    func modelSuggestion(for name: String) async -> Category? {
        let categories = active
        guard let picked = await model.category(for: name, among: categories.map(\.name)) else { return nil }
        return categories.first { $0.name == picked }
    }

    var active: [Category] {
        ((try? context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []).filter { !$0.isArchived }
    }

    /// Purchases of the last 365 days with their category, for history matching.
    func history() -> [(name: String, category: UUID, date: Date)] {
        let since = now().addingTimeInterval(-365 * 86_400)
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>(predicate: #Predicate { $0.date >= since }))) ?? []
        return purchases.compactMap { purchase in purchase.category.map { (purchase.name, $0.id, purchase.date) } }
    }
}
