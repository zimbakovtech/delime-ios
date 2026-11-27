import Foundation
import SwiftData

/// A trip member.
@Model
final class Person {
    @Attribute(.unique) var id: UUID
    var name: String
    var colorIndex: Int
    /// The order they were added (CSV order).
    var sortIndex: Int
    var trip: Trip?
    @Relationship(deleteRule: .nullify, inverse: \Payment.from) var paymentsMade: [Payment] = []
    @Relationship(deleteRule: .nullify, inverse: \Payment.to) var paymentsReceived: [Payment] = []

    init(id: UUID = UUID(), name: String, colorIndex: Int, sortIndex: Int) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.sortIndex = sortIndex
    }

    var initials: String { Self.initials(of: name) }

    /// First letters of the first and last word, at most two, uppercased.
    static func initials(of name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        guard let first = words.first?.first else { return "?" }
        guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }
}
