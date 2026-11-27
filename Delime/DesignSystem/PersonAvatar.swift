import SwiftUI

/// The only way to show a person: initials on their palette colour, named for VoiceOver.
struct PersonAvatar: View {
    let name: String
    let initials: String
    let colorIndex: Int
    var size: CategoryBadge.Size = .regular

    init(_ person: Person, size: CategoryBadge.Size = .regular) {
        self.init(name: person.name, colorIndex: person.colorIndex, size: size)
    }

    init(name: String, colorIndex: Int, size: CategoryBadge.Size = .regular) {
        self.name = name
        self.initials = Person.initials(of: name)
        self.colorIndex = colorIndex
        self.size = size
    }

    var body: some View {
        AvatarCircle(initials: initials, colorIndex: colorIndex, size: size)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement()
            .accessibilityLabel(Text(name))
    }
}

private struct AvatarCircle: View {
    let initials: String
    let colorIndex: Int
    @ScaledMetric private var diameter: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    init(initials: String, colorIndex: Int, size: CategoryBadge.Size) {
        self.initials = initials
        self.colorIndex = colorIndex
        _diameter = ScaledMetric(wrappedValue: size.diameter, relativeTo: .body)
    }

    var body: some View {
        Text(initials)
            .font(.system(size: diameter * 0.4, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(CategoryPalette.glyph(colorIndex))
            .frame(width: diameter, height: diameter)
            .background(CategoryPalette.fill(colorIndex), in: .circle)
            .overlay {
                if contrast == .increased {
                    Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1)
                }
            }
    }
}
