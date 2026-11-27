import SwiftUI

/// Calculator keypad for the purchase editor and Mark as paid. Edits canonical text with "." as the
/// separator ("1240.5"); the key shows the locale's separator. Backspace long-press clears.
struct AmountKeypad: View {
    enum Key: Hashable {
        case digit(Int), separator, delete
    }

    @Binding var text: String
    let fractionDigits: Int

    var body: some View {
        // Digits read at any size; cap growth so the sheet still fits, and offer the Large
        // Content Viewer instead. Capped outside the grid so its scaled key height sees the cap.
        KeypadGrid(text: $text, fractionDigits: fractionDigits)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The text after pressing `key`: at most 12 integer digits and `fractionDigits` decimals,
    /// no leading zeros, "0." when the separator comes first.
    static func apply(_ key: Key, to text: String, fractionDigits: Int) -> String {
        switch key {
        case .delete:
            return String(text.dropLast())
        case .separator:
            guard fractionDigits > 0, !text.contains(".") else { return text }
            return (text.isEmpty ? "0" : text) + "."
        case .digit(let digit):
            if let dot = text.firstIndex(of: ".") {
                return text[text.index(after: dot)...].count < fractionDigits ? text + String(digit) : text
            }
            if text == "0" { return String(digit) }
            return text.count < 12 ? text + String(digit) : text
        }
    }

    /// Trims typed decimals to what a newly chosen currency allows.
    static func clamp(_ text: String, fractionDigits: Int) -> String {
        guard let dot = text.firstIndex(of: ".") else { return text }
        if fractionDigits == 0 { return String(text[..<dot]) }
        return String(text.prefix(text.distance(from: text.startIndex, to: dot) + 1 + fractionDigits))
    }
}

private struct KeypadGrid: View {
    typealias Key = AmountKeypad.Key

    @Binding var text: String
    let fractionDigits: Int
    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .title) private var keyHeight: CGFloat = 56
    @State private var taps = 0

    private static let rows = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]

    var body: some View {
        Grid(horizontalSpacing: Spacing.s, verticalSpacing: Spacing.s) {
            ForEach(Self.rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { key(.digit($0)) }
                }
            }
            GridRow {
                if fractionDigits > 0 {
                    key(.separator)
                } else {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                key(.digit(0))
                key(.delete)
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
    }

    private func key(_ key: Key) -> some View {
        Button {
            press(key)
        } label: {
            label(for: key)
                .font(.title.weight(.medium))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: keyHeight)
                .contentShape(.rect)
        }
        .buttonStyle(KeyStyle())
        .accessibilityShowsLargeContentViewer()
        .modifier(DeleteKeyExtras(isDelete: key == .delete) { press(.delete, clearing: true) })
    }

    @ViewBuilder
    private func label(for key: Key) -> some View {
        switch key {
        case .digit(let digit):
            Text(verbatim: digit.formatted(.number.locale(locale)))
        case .separator:
            Text(verbatim: locale.decimalSeparator ?? ".")
                .accessibilityLabel(Text("Decimal separator"))
        case .delete:
            Image(systemName: "delete.backward")
                .accessibilityLabel(Text("Delete"))
        }
    }

    private func press(_ key: Key, clearing: Bool = false) {
        text = clearing ? "" : AmountKeypad.apply(key, to: text, fractionDigits: fractionDigits)
        taps += 1
    }
}

private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(
                configuration.isPressed ? Color(.systemFill) : Color(.secondarySystemFill),
                in: .rect(cornerRadius: Radius.tile, style: .continuous)
            )
    }
}

/// Backspace: long-press clears, with a matching VoiceOver action.
private struct DeleteKeyExtras: ViewModifier {
    let isDelete: Bool
    let clear: () -> Void

    func body(content: Content) -> some View {
        if isDelete {
            content
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in clear() })
                .accessibilityHint(Text("Touch and hold to clear"))
                .accessibilityAction(named: Text("Clear")) { clear() }
        } else {
            content
        }
    }
}

#Preview("Keypad") {
    @Previewable @State var text = "1240"
    VStack(spacing: Spacing.l) {
        Text(verbatim: text).font(.largeTitle.bold()).monospacedDigit()
        AmountKeypad(text: $text, fractionDigits: 2)
    }
    .padding(Spacing.l)
}

#Preview("No decimals, dark") {
    @Previewable @State var text = ""
    AmountKeypad(text: $text, fractionDigits: 0)
        .padding(Spacing.l)
        .preferredColorScheme(.dark)
}
