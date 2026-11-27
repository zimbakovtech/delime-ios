import DelimeCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A Delime CSV for the share sheet (SPEC §5.7). Only the trips' ids are kept; the text is written
/// when the file is shared, not each time a menu holding the ShareLink is drawn.
struct CSVExportFile: Transferable {
    let name: String
    let tripIDs: [UUID]

    /// All trips ("Delime 2026-11-27.csv") or one trip ("Delime – Thassos, Greece.csv").
    @MainActor
    init(trips: [Trip], single: Bool) {
        name = single ? DelimeCSV.fileName(trip: trips.first?.name) : DelimeCSV.fileName()
        tripIDs = trips.map(\.id)
    }

    @MainActor
    var text: String {
        let trips = (try? DelimeContainer.shared.mainContext.fetch(FetchDescriptor<Trip>())) ?? []
        let byID = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return DelimeCSV.write(Ledger.exportTrips(tripIDs.compactMap { byID[$0] }))
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let text = await file.text
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: file.name)
            try Data(text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
