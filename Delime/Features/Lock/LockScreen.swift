import SwiftUI

/// Shown while locked. Face ID is asked for as it appears; "Unlock" asks again after a cancel.
/// With no `unlock` it is the app-switcher cover (no amounts show), laid out the same so the
/// lock symbol stays put when the cover gives way to the locked screen.
struct LockedView: View {
    var unlock: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            if unlock == nil {
                Label("Delime", systemImage: "lock.fill")
            } else {
                Label("Delime is locked", systemImage: "lock.fill")
            }
        } description: {
            Text("Face ID or your passcode opens Delime.")
        } actions: {
            Button {
                unlock?()
            } label: {
                ProminentLabel("Unlock")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .opacity(unlock == nil ? 0 : 1)
            .disabled(unlock == nil)
            .accessibilityHidden(unlock == nil)
        }
    }
}

#if DEBUG
#Preview("Locked") {
    LockedView {}
}

#Preview("Cover") {
    LockedView()
}
#endif
