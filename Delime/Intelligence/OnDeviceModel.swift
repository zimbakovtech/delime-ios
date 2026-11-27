import DelimeCore
import Foundation
import FoundationModels
import OSLog

/// The on-device model, behind protocols so tests use stubs (SPEC §5.6). Every call returns nil
/// quietly when the model isn't available; nothing it returns is saved without the owner's Save.
protocol CategoryModel: Sendable {
    /// One of `names` for a purchase name, or nil.
    func category(for purchaseName: String, among names: [String]) async -> String?
}

protocol ReceiptModel: Sendable {
    func read(_ text: String) async -> ReceiptReading?
}

/// What the model read off a receipt, as printed.
struct ReceiptReading: Equatable, Sendable {
    var merchant: String
    var total: String
    var currency: String
    var date: String
}

enum OnDeviceModel {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }
}

struct FoundationCategoryModel: CategoryModel {
    func category(for purchaseName: String, among names: [String]) async -> String? {
        guard OnDeviceModel.isAvailable, !names.isEmpty else { return nil }
        do {
            let choice = DynamicGenerationSchema(name: "Category", description: "One of the trip's category names", anyOf: names)
            let schema = try GenerationSchema(root: choice, dependencies: [])
            let session = LanguageModelSession(instructions: """
                You file purchases made on trips with friends into one of the given categories. Names may be English \
                or Macedonian, in Latin or Cyrillic letters (gorivo and benzin are fuel, kafe is coffee, vecera is dinner, \
                pazar is the market). Choose "Other" only when nothing else fits.
                """)
            let response = try await session.respond(to: "Purchase: \(purchaseName)", schema: schema)
            let name = try response.content.value(String.self)
            return names.contains(name) ? name : nil
        } catch {
            Logger.intelligence.info("No category from the model: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

@Generable
struct ReceiptDraft {
    @Guide(description: "The shop, restaurant or company name as printed near the top")
    var merchant: String
    @Guide(description: "The grand total paid, exactly as printed, with its currency symbol or code if shown")
    var total: String
    @Guide(description: "The ISO 4217 code of the total's currency if the receipt shows one, else empty")
    var currency: String
    @Guide(description: "The receipt's date as printed, else empty")
    var date: String
}

struct FoundationReceiptModel: ReceiptModel {
    func read(_ text: String) async -> ReceiptReading? {
        guard OnDeviceModel.isAvailable, !text.isEmpty else { return nil }
        do {
            let session = LanguageModelSession(instructions: """
                You read the text of a photographed receipt and copy out the merchant, the grand total, its currency \
                and the date, exactly as printed. Don't calculate anything.
                """)
            let response = try await session.respond(to: String(text.prefix(4000)), generating: ReceiptDraft.self)
            let draft = response.content
            return ReceiptReading(merchant: draft.merchant, total: draft.total, currency: draft.currency, date: draft.date)
        } catch {
            Logger.intelligence.info("Receipt not read by the model: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
