import Foundation
import OSLog
import SwiftData

/// The one SwiftData store, in the app's own container (no App Group: nothing else reads it).
enum DelimeContainer {
    static let schema = Schema([Trip.self, Person.self, Purchase.self, Payment.self, Receipt.self, Category.self])

    static let shared: ModelContainer = {
        do {
            return try make()
        } catch {
            // Keep the app usable and the file untouched; the root shows the load error.
            Logger.store.error("Store failed to open: \(error.localizedDescription, privacy: .public)")
            loadFailed = true
            return (try? make(inMemory: true)) ?? fallback()
        }
    }()

    nonisolated(unsafe) static var loadFailed = false

    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(schema: schema, url: URL.applicationSupportDirectory.appending(path: "Delime.store"), cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    private static func fallback() -> ModelContainer {
        // shortcut: unreachable in practice (in-memory stores don't fail); crash loudly if it does.
        do { return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true)) } catch {
            preconditionFailure("In-memory store failed: \(error)")
        }
    }
}

extension Logger {
    static let store = Logger(subsystem: "dev.zimbakov.delime", category: "store")
    static let backup = Logger(subsystem: "dev.zimbakov.delime", category: "backup")
    static let lock = Logger(subsystem: "dev.zimbakov.delime", category: "lock")
    static let intelligence = Logger(subsystem: "dev.zimbakov.delime", category: "intelligence")
}
