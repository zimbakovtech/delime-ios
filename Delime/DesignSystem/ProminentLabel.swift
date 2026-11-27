import SwiftUI

/// Label for in-content prominent buttons (`.borderedProminent`): white on the light accent,
/// black on the dark one. White on #43B8D4 is 2.3:1; the system background passes on both (5.8:1 and 9.0:1).
struct ProminentLabel: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title).foregroundStyle(Color(.systemBackground))
    }
}
