import SwiftUI

extension View {
    /// The one failure message for writes: nothing changed, try again. Set the flag when a Ledger call throws.
    func saveErrorAlert(isPresented: Binding<Bool>) -> some View {
        alert("Couldn’t save", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was changed. Try again.")
        }
    }
}
