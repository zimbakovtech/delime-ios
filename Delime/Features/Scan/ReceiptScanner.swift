import DelimeCore
import OSLog
import PhotosUI
import SwiftUI
import Vision
import VisionKit

/// What a scan gives the purchase editor; nothing is saved until the owner taps Save.
struct ReceiptScan: Equatable {
    var photoFileName: String
    var total: Money?
    var date: Date?
    /// Only from the on-device model; the fallback leaves the name empty.
    var merchant: String?
}

/// Reads a receipt photo (SPEC §5.6): Vision finds the text, the on-device model fills a draft,
/// and without the model `ReceiptTextParser` finds the total. Amounts go through `AmountParser`.
enum ReceiptReader {
    static func read(imageData: Data, tripCurrency: String, model: any ReceiptModel = FoundationReceiptModel()) async -> ReceiptScan? {
        guard let fileName = try? ReceiptStore.save(imageData: imageData) else { return nil }
        let text = await recognizeText(in: ReceiptStore.url(for: fileName))
        var scan = ReceiptScan(photoFileName: fileName)
        let guess = ReceiptTextParser.parse(text, defaultCurrency: tripCurrency)
        scan.total = guess.total
        scan.date = guess.date
        if let reading = await model.read(text) {
            let code = reading.currency.uppercased()
            let currency = CurrencyInfo.isKnown(code) ? code : (ReceiptTextParser.currency(in: text) ?? tripCurrency)
            // The model's total counts only when it's printed on the receipt and no total line was
            // found: in testing it once returned an amount the receipt didn't have (DECISIONS #58).
            if !guess.totalFromKeyword, let total = AmountParser.parse(reading.total, defaultCurrency: currency),
               ReceiptTextParser.printedAmounts(in: text, defaultCurrency: tripCurrency).contains(total) {
                scan.total = total
            }
            scan.date = scan.date ?? ReceiptTextParser.date(in: reading.date, timeZone: .current)
            // Receipts print names in capitals; the purchase list uses normal case.
            let merchant = reading.merchant.trimmed
            scan.merchant = (merchant == merchant.uppercased() ? merchant.localizedCapitalized : merchant).nilIfEmpty
        }
        return scan
    }

    /// The recognized lines, top to bottom.
    @concurrent
    static func recognizeText(in url: URL) async -> String {
        guard let image = UIImage(contentsOfFile: url.path)?.cgImage else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "de-DE", "el-GR", "sk-SK", "ru-RU"]
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            Logger.intelligence.info("Text recognition failed: \(error.localizedDescription, privacy: .public)")
            return ""
        }
        let observations = (request.results ?? []).sorted { $0.boundingBox.minY > $1.boundingBox.minY }
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

/// The scanning step: the document camera or a photo, then "Reading the receipt…". Hands the
/// result back; the editor shows it for the owner to confirm. Cancel stops a read in progress.
struct ReceiptScannerSheet: View {
    let tripCurrency: String
    let onScan: (ReceiptScan) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var reading = false
    @State private var readTask: Task<Void, Never>?
    @State private var failed = false
    @State private var noTotal: ReceiptScan?

    var body: some View {
        NavigationStack {
            Group {
                if reading {
                    ProgressView("Reading the receipt…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemGroupedBackground))
                } else {
                    Form {
                        Section {
                            if showsCamera {
                                Button("Scan with camera", systemImage: "doc.viewfinder") { camera = true }
                            }
                            PhotosPicker(selection: $item, matching: .images) {
                                Label("Choose a photo", systemImage: "photo.on.rectangle")
                            }
                            #if DEBUG
                            Button("Use the sample receipt", systemImage: "doc.text") { start(DemoData.sampleReceipt) }
                            #endif
                        } footer: {
                            Text("Delime reads the name, total and date. Nothing is saved until you tap Save.")
                        }
                    }
                }
            }
            .navigationTitle("Scan receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        readTask?.cancel()
                        dismiss()
                    }
                }
            }
            .fullScreenCover(isPresented: $camera) {
                DocumentCamera { data in start(data) }
                    .ignoresSafeArea()
            }
            .onChange(of: item) { _, item in
                guard let item else { return }
                reading = true
                readTask = Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    guard !Task.isCancelled else { return }
                    await read(data)
                }
            }
            .alert("Couldn’t read the photo", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try another photo, or add the purchase by hand.")
            }
            .alert("No total found", isPresented: Binding(get: { noTotal != nil }, set: { if !$0 { noTotal = nil } }), presenting: noTotal) { scan in
                Button("Type the amount") { finish(scan) }
                Button("Try another photo", role: .cancel) { ReceiptStore.delete(scan.photoFileName) }
            } message: { _ in
                Text("The photo stays attached. Type the amount, or try another photo.")
            }
            .task {
                #if DEBUG
                switch DebugLaunch.state {
                case "scanSample": start(DemoData.sampleReceipt)
                case "scanReading": reading = true
                default: break
                }
                #endif
            }
            .onDisappear { readTask?.cancel() }
        }
        .interactiveDismissDisabled(reading)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        // Opaque: at the medium detent the trip's badges showed through the glass as coloured blobs.
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private var showsCamera: Bool {
        #if DEBUG
        if DebugLaunch.state == "scanCamera" { return true }
        #endif
        return VNDocumentCameraViewController.isSupported
    }

    private func start(_ data: Data?) {
        reading = true
        readTask = Task { await read(data) }
    }

    private func read(_ data: Data?) async {
        defer { reading = false }
        guard let data else { return failed = true }
        guard let scan = await ReceiptReader.read(imageData: data, tripCurrency: tripCurrency) else { return failed = true }
        guard !Task.isCancelled else { return ReceiptStore.delete(scan.photoFileName) }
        if scan.total == nil { return noTotal = scan }
        finish(scan)
    }

    private func finish(_ scan: ReceiptScan) {
        onScan(scan)
        dismiss()
    }
}

/// VisionKit's document camera; the first page comes back as JPEG.
struct DocumentCamera: UIViewControllerRepresentable {
    let onScan: (Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, @MainActor VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(_ parent: DocumentCamera) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            parent.onScan(scan.pageCount > 0 ? scan.imageOfPage(at: 0).jpegData(compressionQuality: 0.9) : nil)
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onScan(nil)
            parent.dismiss()
        }
    }
}
