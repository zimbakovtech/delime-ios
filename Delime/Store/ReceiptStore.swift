import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// Receipt photos as JPEG files in Application Support/Receipts, referenced by file name only.
enum ReceiptStore {
    static var directory: URL { URL.applicationSupportDirectory.appending(path: "Receipts", directoryHint: .isDirectory) }

    static func url(for fileName: String) -> URL { directory.appending(path: fileName) }

    /// Saves image data (any format ImageIO reads) as a JPEG whose long edge is at most 2048 px.
    /// Returns the new file's name.
    static func save(imageData: Data, id: UUID = UUID()) throws -> String {
        let jpeg = try jpegData(from: imageData)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(id.uuidString).jpg"
        try jpeg.write(to: url(for: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return name
    }

    /// Writes a JPEG as it is (a restore), under a given safe name.
    static func write(jpeg: Data, fileName: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try jpeg.write(to: url(for: fileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func data(for fileName: String) -> Data? {
        try? Data(contentsOf: url(for: fileName))
    }

    static func delete(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    /// Deletes photo files no receipt refers to (left by deletes whose undo has passed, or a failed save).
    static func removeOrphans(keeping referenced: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where !referenced.contains(name) {
            delete(name)
        }
    }

    enum ImageError: Error { case unreadable }

    static func jpegData(from data: Data, maxPixels: Int = 2048) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImageError.unreadable }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ImageError.unreadable }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ImageError.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.unreadable }
        return output as Data
    }
}
