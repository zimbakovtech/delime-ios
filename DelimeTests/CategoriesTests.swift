import DelimeCore
import Foundation
import SwiftData
import Testing
@testable import Delime

private struct StubModel: CategoryModel {
    let answer: String?
    func category(for purchaseName: String, among names: [String]) async -> String? { answer }
}

@MainActor @Suite(.serialized) struct CategoriesTests {
    @Test func customCategoriesHaveUniqueNames() throws {
        let ledger = try makeLedger()
        let souvenirs = try ledger.addCategory(name: " Souvenirs ", symbol: "gift.fill", colorIndex: 3)
        #expect(souvenirs.name == "Souvenirs")
        #expect(souvenirs.sortIndex == 8)
        #expect(throws: LedgerError.duplicateName) { try ledger.addCategory(name: "souvenirs", symbol: "tag.fill", colorIndex: 0) }
        #expect(throws: LedgerError.duplicateName) { try ledger.updateCategory(souvenirs, name: "Food", symbol: "tag.fill", colorIndex: 0) }
    }

    @Test func deletingMovesPurchasesAndUndoBringsThemBack() throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        let souvenirs = try ledger.addCategory(name: "Souvenirs", symbol: "gift.fill", colorIndex: 3)
        var gift = draft(eur(1000), payers: [(ana, 1000)], splits: [(ana, 1000)], name: "Magnet")
        gift.categoryID = souvenirs.id
        let purchase = try ledger.addPurchase(gift, to: trip)
        let shopping = try #require(ledger.category(.shopping))
        let snapshot = try #require(try ledger.deleteCategory(souvenirs, movingTo: shopping))
        #expect(purchase.category?.id == shopping.id)
        #expect(ledger.category(named: "Souvenirs") == nil)
        try ledger.restore(snapshot)
        #expect(purchase.category?.name == "Souvenirs")
    }

    @Test func builtInsAreNotDeletedAndOtherStaysActive() throws {
        let ledger = try makeLedger()
        let food = try #require(ledger.category(.food))
        #expect(try ledger.deleteCategory(food, movingTo: nil) == nil)
        let other = try #require(ledger.category(.other))
        try ledger.setArchived(other, true)
        #expect(!other.isArchived)
        try ledger.setArchived(food, true)
        #expect(food.isArchived)
        #expect(!ledger.categories().contains { $0.id == food.id })
    }

    @Test func reorderingSavesTheShownOrder() throws {
        let ledger = try makeLedger()
        var ordered = ledger.categories()
        ordered.swapAt(0, 1)
        try ledger.reorderCategories(ordered)
        #expect(ledger.categories().prefix(2).map(\.name) == ["Drinks", "Food"])
    }

    @Test func suggestionsComeFromHistoryThenTheWordListThenTheModel() async throws {
        let ledger = try makeLedger()
        let trip = try ledger.addTrip(.init(name: "Trip", currencyCode: "EUR"))
        let ana = try ledger.addPerson(named: "Ana", to: trip)
        var coffee = draft(eur(300), payers: [(ana, 300)], splits: [(ana, 300)], name: "Kafe Aroma")
        coffee.categoryID = ledger.category(.food)?.id // the owner files it under Food
        try ledger.addPurchase(coffee, to: trip)

        let suggester = CategorySuggester(context: ledger.context, model: StubModel(answer: "Activities"))
        #expect(await suggester.suggestion(for: "кафе арома")?.builtIn == .food, "history beats the word list")
        #expect(await suggester.suggestion(for: "Kafe")?.builtIn == .drinks, "word list")
        #expect(await suggester.suggestion(for: "Zzyzx")?.builtIn == .activities, "the model last")
        let silent = CategorySuggester(context: ledger.context, model: StubModel(answer: nil))
        #expect(await silent.suggestion(for: "Zzyzx") == nil, "no model, no suggestion")
        let invented = CategorySuggester(context: ledger.context, model: StubModel(answer: "Spaceships"))
        #expect(await invented.suggestion(for: "Zzyzx") == nil, "only the trip's own category names")
    }
}
