import DelimeCore
import SwiftUI
import UniformTypeIdentifiers

/// A Delime CSV for the share sheet, written to a temporary file when shared (SPEC §5.7).
struct CSVExportFile: Transferable {
    let name: String
    let text: String

    /// All trips ("Delime 2026-11-27.csv") or one trip ("Delime – Thassos, Greece.csv").
    @MainActor
    init(trips: [Trip], single: Bool) {
        name = single ? DelimeCSV.fileName(trip: trips.first?.name) : DelimeCSV.fileName()
        text = DelimeCSV.write(Ledger.exportTrips(trips))
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: file.name)
            try Data(file.text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
