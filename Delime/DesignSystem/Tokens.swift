import CoreGraphics

import SwiftUI

extension Color {
    /// Petrol blue (#0B6F8A light, #43B8D4 dark), set explicitly: the global accent didn't reach the views.
    static let brand = Color("AccentColor")
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

/// Corner radii; use with `.rect(cornerRadius:style: .continuous)`.
enum Radius {
    static let control: CGFloat = 12
    static let tile: CGFloat = 16
    static let card: CGFloat = 22
}
