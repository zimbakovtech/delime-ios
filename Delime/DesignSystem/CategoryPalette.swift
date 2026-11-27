import SwiftUI
import UIKit

/// The 12 palette colours, indexed by `the `colorIndex` of a category, person or trip`. Light mode: dark fill with a
/// white glyph; dark mode: lighter fill with a black glyph. Every pair is at least 4.5:1.
/// Increase Contrast keeps these columns; `CategoryBadge` adds a stroke instead.
enum CategoryPalette {
    static let count = 12

    /// The colour the fewest of `used` have (ties: the lower index), for a new person or category.
    static func leastUsed(_ used: [Int]) -> Int {
        var counts = Array(repeating: 0, count: count)
        for index in used { counts[(index % count + count) % count] += 1 }
        return counts.indices.min { counts[$0] != counts[$1] ? counts[$0] < counts[$1] : $0 < $1 } ?? 0
    }

    static func fill(_ index: Int) -> Color {
        fills[wrapped(index)]
    }

    static func glyph(_ index: Int) -> Color {
        glyphColor
    }

    static func name(_ index: Int) -> LocalizedStringResource {
        names[wrapped(index)]
    }

    private static let fills: [Color] = [
        adaptive(light: 0xC62828, dark: 0xE5534B),
        adaptive(light: 0xC2410C, dark: 0xE8743B),
        adaptive(light: 0xA16207, dark: 0xD4A017),
        adaptive(light: 0x4D7C0F, dark: 0x7FB53A),
        adaptive(light: 0x15803D, dark: 0x3FB868),
        adaptive(light: 0x0F766E, dark: 0x2DB3A3),
        adaptive(light: 0x0E7490, dark: 0x30A9C9),
        adaptive(light: 0x1D4ED8, dark: 0x5B8DEF),
        adaptive(light: 0x4338CA, dark: 0x8A84F0),
        adaptive(light: 0x7E22CE, dark: 0xB67AE8),
        adaptive(light: 0xBE185D, dark: 0xE8609A),
        adaptive(light: 0x8B5E34, dark: 0xC08A5A),
    ]

    private static let names: [LocalizedStringResource] = [
        "Red", "Orange", "Amber", "Lime", "Green", "Teal",
        "Cyan", "Blue", "Indigo", "Purple", "Pink", "Brown",
    ]

    private static let glyphColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })

    private static func wrapped(_ index: Int) -> Int {
        (index % count + count) % count
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            rgb(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
