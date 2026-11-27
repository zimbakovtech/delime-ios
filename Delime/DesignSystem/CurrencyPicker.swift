import DelimeCore
import SwiftUI

/// Searchable ISO currency list with `suggested` codes first (SPEC §4): the trip currency, home,
/// EUR and recently used ones.
struct CurrencyPicker: View {
    @Binding var selection: String
    var suggested: [String]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var query = ""

    var body: some View {
        let matches = CurrencyInfo.allCodes
            .filter { query.isEmpty || $0.localizedStandardContains(query) || name(for: $0).localizedStandardContains(query) }
            .sorted { name(for: $0).localizedStandardCompare(name(for: $1)) == .orderedAscending }
        NavigationStack {
            List {
                if query.isEmpty, !uniqueSuggested.isEmpty {
                    Section("Suggested") { rows(uniqueSuggested) }
                }
                Section {
                    rows(matches)
                } header: {
                    if query.isEmpty { Text("All currencies") }
                }
            }
            .overlay {
                if matches.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Name or code"))
            .navigationTitle("Currency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private func rows(_ codes: [String]) -> some View {
        ForEach(codes, id: \.self) { code in
            Button {
                selection = code
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name(for: code)).foregroundStyle(.primary)
                        Text(verbatim: code).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if code == selection {
                        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                    }
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(code == selection ? .isSelected : [])
        }
    }

    private var uniqueSuggested: [String] {
        var seen = Set<String>()
        return suggested.map { $0.uppercased() }.filter { CurrencyInfo.isKnown($0) && seen.insert($0).inserted }
    }

    private func name(for code: String) -> String {
        locale.localizedString(forCurrencyCode: code) ?? code
    }
}

#Preview {
    @Previewable @State var code = "EUR"
    CurrencyPicker(selection: $code, suggested: ["EUR", "MKD", "USD"])
}
