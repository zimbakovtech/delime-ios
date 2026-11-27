import SwiftUI

/// The one custom-glass element: adds a purchase on the trip screen.
struct FloatingAddButton: View {
    private let action: () -> Void
    private let scan: (() -> Void)?
    @State private var taps = 0

    /// `scan` adds "Scan receipt" to the button's long-press menu.
    init(scan: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.action = action
        self.scan = scan
    }

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                // White on the light accent, black on the dark one: both pass 4.5:1.
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 56, height: 56)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.brand).interactive(), in: .circle)
        // Fixed 56 pt control: cap the glyph and offer the Large Content Viewer instead.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(Text("Add purchase"))
        .accessibilityShowsLargeContentViewer()
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .contextMenu {
            if let scan {
                Button("Add purchase", systemImage: "plus", action: action)
                Button("Scan receipt", systemImage: "doc.text.viewfinder", action: scan)
            }
        }
        .accessibilityActions {
            if let scan { Button("Scan receipt", action: scan) }
        }
    }
}

#Preview("Light") {
    FloatingAddButton {}
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(Spacing.l)
}

#Preview("Dark") {
    FloatingAddButton {}
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(Spacing.l)
        .preferredColorScheme(.dark)
}
