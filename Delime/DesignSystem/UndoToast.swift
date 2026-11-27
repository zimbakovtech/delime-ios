import OSLog
import SwiftData
import SwiftUI

/// One undoable action, shown by `.undoToast(_:)`. `message` is already localized by the caller.
struct UndoItem: Identifiable, Equatable {
    let id: UUID
    let message: String
    /// Throws when the write fails; the toast then discards it and says nothing was changed.
    let undo: @MainActor () throws -> Void

    static func == (lhs: UndoItem, rhs: UndoItem) -> Bool {
        lhs.id == rhs.id
    }
}

extension View {
    /// Shows `item` in a bottom capsule with an Undo button for 4 s (15 s with VoiceOver), then clears it.
    /// Apply inside a tab's content so the safe area keeps it above the tab bar.
    func undoToast(_ item: Binding<UndoItem?>) -> some View {
        modifier(UndoToastModifier(item: item))
    }
}

private struct UndoToastModifier: ViewModifier {
    @Binding var item: UndoItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.modelContext) private var modelContext
    @State private var undos = 0
    @State private var undoFailed = false

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            ZStack {
                if let current = item {
                    UndoToast(item: current) { undo(current) }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .task(id: current.id) {
                            AccessibilityNotification.Announcement(String(localized: "\(current.message). Undo available.")).post()
                            // VoiceOver users need time to reach the toast after the announcement.
                            try? await Task.sleep(for: .seconds(voiceOver ? 15 : 4))
                            guard !Task.isCancelled else { return }
                            item = nil
                        }
                }
            }
            .animation(.snappy, value: item?.id)
        }
        .sensoryFeedback(.success, trigger: undos)
        .saveErrorAlert(isPresented: $undoFailed)
    }

    private func undo(_ current: UndoItem) {
        item = nil
        do {
            try current.undo()
            undos += 1
        } catch {
            // Drops the half-made undo, so the alert's "Nothing was changed" holds.
            modelContext.rollback()
            Logger.store.error("Undo failed: \(error.localizedDescription, privacy: .public)")
            undoFailed = true
        }
    }
}

private struct UndoToast: View {
    let item: UndoItem
    let undo: () -> Void

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(item.message)
            Button("Undo", action: undo)
                .fontWeight(.semibold)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .font(.subheadline)
        .padding(.horizontal, Spacing.l)
        .glassEffect()
        .padding(.horizontal, Spacing.l)
        .padding(.bottom, Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Undo"), undo)
    }
}

#Preview {
    @Previewable @State var item: UndoItem?
    Button(String("Delete")) {
        item = UndoItem(id: UUID(), message: "Deleted · Dinner", undo: {})
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .undoToast($item)
}

#Preview("Dark") {
    @Previewable @State var item: UndoItem? = UndoItem(id: UUID(), message: "Deleted · Dinner", undo: {})
    Color.clear
        .undoToast($item)
        .preferredColorScheme(.dark)
}
