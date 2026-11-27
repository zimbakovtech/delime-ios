import DelimeCore
import SwiftUI

/// Settings → Exchange rates: "1 EUR = 61,5 ден" for each currency, typed by the owner.
struct ExchangeRatesView: View {
    @AppStorage(Settings.Key.homeCurrency) private var home = CurrencyInfo.defaultHome
    @State private var rates: [String: String] = Settings.rates
    @State private var adding = false
    @State private var added = "USD"
    /// Rates that didn't read when their field lost focus; cleared as the owner types.
    @State private var invalid: Set<String> = []
    @FocusState private var focused: String?

    var body: some View {
        List {
            Section {
                ForEach(codes, id: \.self) { code in
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        RateRow(from: code, to: home, text: binding(code))
                            .focused($focused, equals: code)
                        if invalid.contains(code) {
                            Text("Type a rate like \(Decimal(sign: .plus, exponent: -1, significand: 615), format: .number)")
                                .font(.footnote)
                                .foregroundStyle(CategoryPalette.fill(0))
                        }
                    }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { remove(code) }
                        }
                }
                Button("Add currency", systemImage: "plus") { adding = true }
            } footer: {
                Text("Delime never downloads rates. A saved purchase keeps its rate when you change one here.")
            }
        }
        .navigationTitle("Exchange rates")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if codes.isEmpty {
                ContentUnavailableView("No rates yet", systemImage: "arrow.left.arrow.right",
                                       description: Text("Add a currency, or type a rate the first time a purchase uses one."))
            }
        }
        .sheet(isPresented: $adding) {
            CurrencyPicker(selection: Binding(get: { added }, set: { code in
                added = code
                if code != home, rates[code] == nil { rates[code] = "" }
                focused = code
            }), suggested: ["EUR", "USD", "GBP", "CHF"] + Settings.recentCurrencies)
        }
        .onChange(of: focused) { previous, _ in
            if let previous { commit(previous) }
        }
        .onDisappear { codes.forEach(commit) }
    }

    private var codes: [String] { rates.keys.filter { $0 != home }.sorted() }

    private func binding(_ code: String) -> Binding<String> {
        Binding(get: { rates[code].map { PurchaseForm.editable($0) } ?? "" }, set: {
            rates[code] = $0
            invalid.remove(code)
        })
    }

    /// Saves a typed rate when it reads; an empty one is dropped, and one that doesn't read says so.
    private func commit(_ code: String) {
        guard let text = rates[code] else { return }
        if let rate = CurrencyConverter.parseRate(text) {
            Settings.setRate(rate, for: code)
            rates[code] = CurrencyConverter.rateString(rate)
        } else if text.trimmed.isEmpty {
            remove(code)
        } else {
            invalid.insert(code)
        }
    }

    private func remove(_ code: String) {
        Settings.removeRate(for: code)
        rates = Settings.rates
    }
}
