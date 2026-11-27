import OSLog
import PhotosUI
import SwiftUI
import UIKit

/// Receipt photos in the purchase editor: camera or library, several per purchase; tap to view,
/// delete with undo (the file stays until the purchase is saved or the next launch).
struct ReceiptsSection: View {
    @Binding var fileNames: [String]
    @Binding var undo: UndoItem?
    var scan: (() -> Void)?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var takesPhoto = false
    @State private var viewing: ReceiptViewerItem?
    @State private var failed = false

    var body: some View {
        Section("Receipts") {
            if !fileNames.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Spacing.s) {
                        ForEach(Array(fileNames.enumerated()), id: \.element) { index, name in
                            Button {
                                viewing = ReceiptViewerItem(fileNames: fileNames, index: index)
                            } label: {
                                ReceiptThumbnail(fileName: name)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Receipt \(index + 1) of \(fileNames.count)"))
                            .contextMenu {
                                Button("Delete photo", systemImage: "trash", role: .destructive) { remove(name) }
                            }
                        }
                    }
                    .padding(.vertical, Spacing.xs)
                }
                .scrollIndicators(.hidden)
            }
            if let scan {
                Button("Scan receipt", systemImage: "doc.text.viewfinder", action: scan)
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo", systemImage: "camera") { takesPhoto = true }
            }
            PhotosPicker(selection: $pickerItems, matching: .images) {
                Label("Choose photos", systemImage: "photo.on.rectangle")
            }
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await add(items) }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraPicker { data in
                if let name = try? ReceiptStore.save(imageData: data) { fileNames.append(name) } else { failed = true }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $viewing) { item in
            ReceiptViewer(item: item) { name in remove(name) }
        }
        .alert("Couldn’t add the photo", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try another photo.")
        }
    }

    private func add(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self), let name = try? ReceiptStore.save(imageData: data) else {
                failed = true
                continue
            }
            fileNames.append(name)
        }
        pickerItems = []
    }

    private func remove(_ name: String) {
        guard let index = fileNames.firstIndex(of: name) else { return }
        fileNames.remove(at: index)
        undo = UndoItem(id: UUID(), message: String(localized: "Deleted · Receipt photo")) {
            fileNames.insert(name, at: min(index, fileNames.count))
        }
    }
}

struct ReceiptThumbnail: View {
    let fileName: String
    var size = CGSize(width: 72, height: 96)
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color(.tertiarySystemFill)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: Radius.control, style: .continuous))
        .accessibilityHidden(true)
        .task(id: fileName) { image = await ReceiptImages.thumbnail(fileName) }
    }
}

enum ReceiptImages {
    static func thumbnail(_ fileName: String) async -> UIImage? {
        let url = ReceiptStore.url(for: fileName)
        return await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url), let jpeg = try? ReceiptStore.jpegData(from: data, maxPixels: 300) else { return nil }
            return UIImage(data: jpeg)
        }.value
    }

    static func full(_ fileName: String) async -> UIImage? {
        let url = ReceiptStore.url(for: fileName)
        return await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path) }.value
    }
}

struct ReceiptViewerItem: Identifiable {
    let id = UUID()
    let fileNames: [String]
    let index: Int
}

/// Full screen with zoom and share; delete hands the name back for undo.
struct ReceiptViewer: View {
    let item: ReceiptViewerItem
    var onDelete: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int

    init(item: ReceiptViewerItem, onDelete: ((String) -> Void)? = nil) {
        self.item = item
        self.onDelete = onDelete
        _selection = State(initialValue: item.index)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(Array(item.fileNames.enumerated()), id: \.offset) { index, name in
                    ZoomableReceipt(fileName: name).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: item.fileNames.count > 1 ? .always : .never))
            .background(Color.black)
            .navigationTitle(item.fileNames.count > 1 ? String(localized: "Receipt \(selection + 1) of \(item.fileNames.count)") : String(localized: "Receipt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if item.fileNames.indices.contains(selection) {
                        ShareLink(item: ReceiptStore.url(for: item.fileNames[selection]))
                        if let onDelete {
                            Button("Delete photo", systemImage: "trash") {
                                onDelete(item.fileNames[selection])
                                dismiss()
                            }
                        }
                    }
                }
            }
        }
        // Photos read best on black; the bar stays legible on it.
        .preferredColorScheme(.dark)
    }
}

private struct ZoomableReceipt: View {
    let fileName: String
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(MagnifyGesture()
                        .onChanged { scale = min(max(lastScale * $0.magnification, 1), 6) }
                        .onEnded { _ in lastScale = scale; if scale == 1 { offset = .zero; lastOffset = .zero } })
                    .simultaneousGesture(DragGesture()
                        .onChanged { value in
                            guard scale > 1 else { return }
                            offset = CGSize(width: lastOffset.width + value.translation.width, height: lastOffset.height + value.translation.height)
                        }
                        .onEnded { _ in lastOffset = offset })
                    .onTapGesture(count: 2) {
                        withAnimation(.snappy) {
                            scale = scale > 1 ? 1 : 2.5
                            lastScale = scale
                            offset = .zero
                            lastOffset = .zero
                        }
                    }
                    .accessibilityLabel(Text("Receipt photo"))
                    .accessibilityHint(Text("Pinch or double-tap to zoom"))
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: fileName) { image = await ReceiptImages.full(fileName) }
    }
}

/// The camera, for a receipt photo.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                parent.onImage(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
