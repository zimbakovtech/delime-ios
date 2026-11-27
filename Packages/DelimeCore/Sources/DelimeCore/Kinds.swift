import Foundation

public enum TripType: String, Codable, Sendable, CaseIterable {
    case vacation, household, couple, event, other

    public var symbol: String {
        switch self {
        case .vacation: "beach.umbrella.fill"
        case .household: "house.fill"
        case .couple: "heart.fill"
        case .event: "party.popper.fill"
        case .other: "suitcase.fill"
        }
    }
}

public enum PurchaseSource: String, Codable, Sendable {
    case manual, imported, scanned
}

/// The Flutter app's eight categories, same names and order (import depends on the names).
public enum BuiltInCategory: String, Codable, Sendable, CaseIterable {
    case food, drinks, transport, accommodation, groceries, activities, shopping, other

    public var name: String {
        switch self {
        case .food: "Food"
        case .drinks: "Drinks"
        case .transport: "Transport"
        case .accommodation: "Accommodation"
        case .groceries: "Groceries"
        case .activities: "Activities"
        case .shopping: "Shopping"
        case .other: "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .drinks: "wineglass.fill"
        case .transport: "car.fill"
        case .accommodation: "bed.double.fill"
        case .groceries: "cart.fill"
        case .activities: "figure.hiking"
        case .shopping: "bag.fill"
        case .other: "square.grid.2x2.fill"
        }
    }

    /// Index into the 12-colour palette.
    public var colorIndex: Int {
        switch self {
        case .food: 1
        case .drinks: 9
        case .transport: 7
        case .accommodation: 8
        case .groceries: 4
        case .activities: 5
        case .shopping: 10
        case .other: 11
        }
    }

    /// The symbol a category created by import gets.
    public static let customSymbol = "tag.fill"
}
