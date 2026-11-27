import Foundation
import SwiftData

/// A receipt photo. Only the file name is stored, never a path: the file lives in
/// Application Support/Receipts, which iOS may move during an update.
@Model
final class Receipt {
    @Attribute(.unique) var id: UUID
    var fileName: String
    var createdAt: Date
    var purchase: Purchase?

    init(id: UUID = UUID(), fileName: String, createdAt: Date = .now) {
        self.id = id
        self.fileName = fileName
        self.createdAt = createdAt
    }
}
