import SwiftUI

/// A category's (or trip type's) SF Symbol in its palette circle. Hidden from VoiceOver: the category
/// name is always shown beside it.
struct CategoryBadge: View {
    enum Size {
        case small, regular, large

        var diameter: CGFloat {
            switch self {
            case .small: 28
            case .regular: 36
            case .large: 52
            }
        }
    }

    private let symbol: String
    private let colorIndex: Int
    private let size: Size

    init(symbol: String, colorIndex: Int, size: Size = .regular) {
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.size = size
    }

    var body: some View {
        // Scales with Dynamic Type up to AX1, then stays put so rows keep room for text.
        BadgeCircle(symbol: symbol, colorIndex: colorIndex, size: size)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityHidden(true)
    }
}

private struct BadgeCircle: View {
    let symbol: String
    let colorIndex: Int
    @ScaledMetric private var diameter: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    init(symbol: String, colorIndex: Int, size: CategoryBadge.Size) {
        self.symbol = symbol
        self.colorIndex = colorIndex
        _diameter = ScaledMetric(wrappedValue: size.diameter, relativeTo: .body)
    }

    var body: some View {
        // Fit inside an inset square so wide glyphs (banknote, car) never touch the edge.
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(CategoryPalette.glyph(colorIndex))
            .frame(width: diameter * 0.54, height: diameter * 0.54)
            .frame(width: diameter, height: diameter)
            .background(CategoryPalette.fill(colorIndex), in: .circle)
            .overlay {
                if contrast == .increased {
                    Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1)
                }
            }
    }
}

private let previewSymbols = [
    "cart.fill", "fork.knife", "cup.and.saucer.fill", "tram.fill", "car.fill", "house.fill",
    "bolt.fill", "bag.fill", "cross.case.fill", "scissors", "ticket.fill", "repeat",
]

private struct BadgeGallery: View {
    var body: some View {
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.m) {
                CategoryBadge(symbol: "cart.fill", colorIndex: 4, size: .small)
                CategoryBadge(symbol: "cart.fill", colorIndex: 4)
                CategoryBadge(symbol: "cart.fill", colorIndex: 4, size: .large)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: Spacing.m) {
                ForEach(0..<CategoryPalette.count, id: \.self) { index in
                    CategoryBadge(symbol: previewSymbols[index], colorIndex: index)
                }
            }
        }
        .padding(Spacing.l)
    }
}

#Preview("Light") {
    BadgeGallery()
}

#Preview("Dark") {
    BadgeGallery()
        .preferredColorScheme(.dark)
}
