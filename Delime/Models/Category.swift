import DelimeCore
import Foundation
import SwiftData

/// A purchase category, shared by all trips: a built-in one or the owner's own.
@Model
final class Category {
    @Attribute(.unique) var id: UUID
    var name: String
    var symbol: String
    var colorIndex: Int
    var sortIndex: Int
    var isArchived: Bool
    /// `BuiltInCategory` raw value for the eight built-ins; nil for custom ones.
    var builtInKey: String?
    @Relationship(deleteRule: .nullify, inverse: \Purchase.category) var purchases: [Purchase] = []

    init(id: UUID = UUID(), name: String, symbol: String, colorIndex: Int, sortIndex: Int, isArchived: Bool = false, builtInKey: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.sortIndex = sortIndex
        self.isArchived = isArchived
        self.builtInKey = builtInKey
    }

    var builtIn: BuiltInCategory? { builtInKey.flatMap(BuiltInCategory.init(rawValue:)) }
}
