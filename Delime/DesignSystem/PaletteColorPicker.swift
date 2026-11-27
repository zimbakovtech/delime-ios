import SwiftUI

/// The 12 palette colours. The selected swatch carries a checkmark, so color is never the only signal.
struct PaletteColorPicker: View {
    @Binding var selection: Int
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Spacing.s)], spacing: Spacing.s) {
            ForEach(0..<CategoryPalette.count, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(CategoryPalette.fill(index))
                        .overlay {
                            if contrast == .increased {
                                Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1)
                            }
                            if index == selection {
                                // Fixed size: the swatch is a fixed 44 pt target.
                                Image(systemName: "checkmark")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(CategoryPalette.glyph(index))
                            }
                        }
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(CategoryPalette.name(index)))
                .accessibilityAddTraits(index == selection ? .isSelected : [])
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

#if DEBUG
#Preview {
    @Previewable @State var index = 4
    Form { PaletteColorPicker(selection: $index) }
}
#endif
