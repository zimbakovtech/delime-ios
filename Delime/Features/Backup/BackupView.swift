import DelimeCore
import OSLog
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Backup and data (SPEC §5.8): automatic backup, export and restore, CSV, delete all.
/// Restore and delete all are two of the three actions in the app that ask first.
struct BackupView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Query(sort: \Trip.createdAt) private var trips: [Trip]
    @State private var exportFile: BackupFile?
    @State private var exporting = false
    @State private var restoring = false
    @State private var pending: PendingRestore?
    @State private var needsFolder: BackupDocument?
    /// A picked backup whose photos are in a folder the owner is choosing now.
    @State private var waitingForPhotos: BackupDocument?
    @State private var importingCSV = false
    @State private var confirmsDelete = false
    @State private var problem: String?
    @State private var status: String?
    @State private var working = false
    @State private var saves = 0
    @State private var deletions = 0

    struct PendingRestore: Identifiable {
        let id = UUID()
        let document: BackupDocument
        let images: [UUID: Data]

        var missingPhotos: Int {
            document.trips.flatMap(\.purchases).flatMap(\.receipts).filter { $0.imageData == nil && images[$0.id] == nil && !ReceiptStore.exists($0.fileName) }.count
        }
    }

    var body: some View {
        alerts(files.sheet(isPresented: $importingCSV) { ImportSheet(url: nil) })
    }

    /// The list with the export and restore pickers.
    private var files: some View {
        ScrollViewReader { proxy in
        List {
            AutoBackupSection()
            Section {
                Button("Export backup", systemImage: "square.and.arrow.up") { Task { await export() } }
                    .disabled(working)
                Button("Restore from backup", systemImage: "clock.arrow.circlepath") { restoring = true }
                    .disabled(working)
                if working {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } footer: {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if let status { Text(status).foregroundStyle(.primary) }
                    Text("An exported backup is one file with the receipt photos in it, to save or AirDrop anywhere. To restore an automatic backup, choose its folder.")
                }
            }
            Section {
                Button("Import CSV", systemImage: "square.and.arrow.down") { importingCSV = true }
                if !trips.isEmpty {
                    ShareLink(item: CSVExportFile(trips: trips, single: false), preview: SharePreview(DelimeCSV.fileName())) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("CSV")
            }
            Section {
                Button("Delete all data", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    .foregroundStyle(CategoryPalette.fill(0))
                    .id("bottom")
            }
        }
        .onAppear {
            #if DEBUG
            if DebugLaunch.arguments.bool(forKey: "DelimeScrollBottom") { proxy.scrollTo("bottom") }
            #endif
        }
        }
        .navigationTitle("Backup and data")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json,
                      defaultFilename: String(localized: "Delime backup \(Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))")) { result in
            switch result {
            case .success:
                saves += 1
            case .failure(let error):
                Logger.backup.error("Backup export failed: \(error.localizedDescription, privacy: .public)")
                problem = String(localized: "Couldn’t save the backup. Try again.")
            }
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.json, .folder], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { Task { await read(url) } } else { waitingForPhotos = nil }
        } onCancellation: {
            waitingForPhotos = nil
        }
    }

    /// Restore, delete all and problems, apart so the body type-checks in time.
    private func alerts(_ content: some View) -> some View {
        content
        .alert("Replace all data?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { pending in
            Button("Replace", role: .destructive) { restore(pending) }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(restoreMessage(pending))
        }
        .alert("Receipt photos are in the backup folder", isPresented: Binding(get: { needsFolder != nil }, set: { if !$0 { needsFolder = nil } }),
               presenting: needsFolder) { document in
            Button("Choose the folder") {
                waitingForPhotos = document
                restoring = true
            }
            Button("Restore without photos") { pending = PendingRestore(document: document, images: [:]) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This backup keeps its photos in the Receipts folder beside it. Choose the folder that holds the backup to bring them back too.")
        }
        .confirmationDialog("Delete all data?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete all data", role: .destructive, action: deleteAll)
        } message: {
            if Settings.autoBackup == nil {
                Text("Trips, people, purchases, payments, receipt photos, categories and typed rates are removed. Your preferences stay.")
            } else {
                Text("Trips, people, purchases, payments, receipt photos, categories and typed rates are removed, and automatic backup turns off. Your preferences stay.")
            }
        }
        .alert(Text(problem ?? ""), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: saves)
        .sensoryFeedback(.impact(weight: .light), trigger: deletions)
        #if DEBUG
        .task {
            if DebugLaunch.state == "restore", let document = try? Ledger(context: context).makeBackup(embedImages: false) {
                pending = PendingRestore(document: document, images: [:])
            }
        }
        #endif
    }

    private var ledger: Ledger { Ledger(context: context) }

    private func export() async {
        working = true
        defer { working = false }
        do {
            exportFile = BackupFile(data: try await Self.embedPhotos(in: ledger.makeBackup(embedImages: false)))
            exporting = true
        } catch {
            Logger.backup.error("Backup failed: \(error.localizedDescription, privacy: .public)")
            problem = String(localized: "Couldn’t create the backup. Try again.")
        }
    }

    /// A folder: its newest automatic backup and photos. A file: the backup, with photos embedded or
    /// from the Receipts folder beside it when that can be read.
    private func read(_ url: URL) async {
        let waiting = waitingForPhotos
        waitingForPhotos = nil
        working = true
        defer { working = false }
        do {
            if url.hasDirectoryPath {
                // The folder holding a picked backup's photos, or a folder to restore its newest backup from.
                if let waiting {
                    return pending = PendingRestore(document: waiting, images: await BackupFolder.images(for: waiting, inFolder: url))
                }
                let found = try await BackupFolder.newestBackup(in: url)
                return pending = PendingRestore(document: found.document, images: found.images)
            }
            let document = try await Self.document(at: url)
            let images = await BackupFolder.images(for: document, inFolder: url.deletingLastPathComponent())
            let candidate = PendingRestore(document: document, images: images)
            if candidate.missingPhotos > 0 { needsFolder = document } else { pending = candidate }
        } catch BackupError.newerVersion {
            problem = String(localized: "This backup is from a newer version of Delime. Update Delime, then restore it.")
        } catch BackupError.damaged {
            problem = String(localized: "This backup is damaged. Nothing was changed.")
        } catch {
            problem = String(localized: "This isn’t a Delime backup. Choose a file or folder Delime made.")
        }
    }

    /// Off the main thread: with a few hundred photos the file is a hundred MB or more.
    @concurrent
    private static func embedPhotos(in document: BackupDocument) async throws -> Data {
        var document = document
        for trip in document.trips.indices {
            for purchase in document.trips[trip].purchases.indices {
                for (index, receipt) in document.trips[trip].purchases[purchase].receipts.enumerated() {
                    document.trips[trip].purchases[purchase].receipts[index].imageData = ReceiptStore.data(for: receipt.fileName)
                }
            }
        }
        return try document.encoded()
    }

    @concurrent
    private static func document(at url: URL) async throws -> BackupDocument {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try BackupDocument.decode(Data(contentsOf: url))
    }

    private func restoreMessage(_ pending: PendingRestore) -> String {
        let document = pending.document
        let purchases = document.trips.reduce(0) { $0 + $1.purchases.count }
        let date = document.exportedAt.formatted(.dateTime.day().month(.abbreviated).year())
        var text = inflected("Backup from \(date): ^[\(document.trips.count) trip](inflect: true) and ^[\(purchases) purchase](inflect: true).")
        if pending.missingPhotos > 0 {
            text += " " + inflected("^[\(pending.missingPhotos) receipt photo](inflect: true) missing from this backup won’t be restored.")
        }
        return text + " " + String(localized: "It replaces everything now in Delime.")
    }

    private func restore(_ pending: PendingRestore) {
        do {
            let summary = try ledger.restore(pending.document) { record in record.imageData ?? pending.images[record.id] }
            saves += 1
            status = inflected("Restored ^[\(summary.trips) trip](inflect: true) and ^[\(summary.purchases) purchase](inflect: true)")
            router.path = []
        } catch {
            Logger.backup.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            problem = String(localized: "Couldn’t restore this backup. Try again.")
        }
    }

    private func deleteAll() {
        do {
            try ledger.deleteAllData()
            deletions += 1
            status = String(localized: "All data deleted")
            router.path = []
        } catch {
            problem = String(localized: "Couldn’t delete the data. Nothing was changed. Try again.")
        }
    }
}

/// A backup JSON for the Files exporter.
struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
