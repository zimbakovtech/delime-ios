import DelimeCore
import SwiftData
import SwiftUI

/// Settings (SPEC §5.10): home currency and rates, categories, Face ID, backup and data, about.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Settings.Key.homeCurrency) private var homeCurrency = CurrencyInfo.defaultHome
    @AppStorage(Settings.Key.showHomeCurrency) private var showHomeCurrency = true
    @AppStorage(Settings.Key.lockMode) private var lockMode = Settings.LockMode.afterFiveMinutes.rawValue
    @State private var picksHome = false
    @State private var newHome: String?
    @State private var pickedHome = CurrencyInfo.defaultHome

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                Button { picksHome = true } label: {
                    LabeledContent("Home currency") {
                        HStack(spacing: Spacing.s) {
                            Text(verbatim: homeCurrency).foregroundStyle(.secondary)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(.rect)
                }
                .tint(.primary)
                Toggle("Show home currency", isOn: $showHomeCurrency)
                NavigationLink(value: Destination.exchangeRates) {
                    Text("Exchange rates")
                }
            } header: {
                Text("Currency")
            } footer: {
                Text("Trips in another currency show their totals in \(homeCurrency) too, at the rates you typed.")
            }
            Section {
                NavigationLink("Categories", value: Destination.categories)
            }
            Section {
                Picker(selection: $lockMode) {
                    Text("Off").tag(Settings.LockMode.off.rawValue)
                    Text("On launch").tag(Settings.LockMode.onLaunch.rawValue)
                    Text("After 5 minutes away").tag(Settings.LockMode.afterFiveMinutes.rawValue)
                } label: {
                    Text("Face ID")
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .id("lower")
            } header: {
                Text("Face ID")
            } footer: {
                Text("Face ID or your passcode opens Delime. While the lock is on, the app switcher shows a cover instead of your trips.")
            }
            Section {
                NavigationLink("Backup and data", value: Destination.backup)
            }
            Section {
                LabeledContent("Version", value: Self.version)
            } header: {
                Text("About")
            } footer: {
                Text("Everything stays on this iPhone. Delime has no account and sends nothing anywhere.")
            }
            #if DEBUG
            Section {
                NavigationLink("Developer", value: Destination.debugMenu)
            }
            #endif
        }
        .onAppear {
            #if DEBUG
            if DebugLaunch.arguments.bool(forKey: "DelimeScrollBottom") { proxy.scrollTo("lower", anchor: .top) }
            #endif
        }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $picksHome) {
            CurrencyPicker(selection: Binding(get: { homeCurrency }, set: { code in
                if code != homeCurrency { newHome = code }
            }), suggested: ["MKD", "EUR", "USD"] + Settings.recentCurrencies)
        }
        .alert("Change the home currency?", isPresented: Binding(get: { newHome != nil }, set: { if !$0 { newHome = nil } }),
               presenting: newHome) { code in
            Button("Change to \(code)") { changeHome(to: code) }
            Button("Cancel", role: .cancel) {}
        } message: { code in
            Text("Rates are typed against the home currency, so you’ll type them again against \(code). Saved purchases keep their rates.")
        }
    }

    private func changeHome(to code: String) {
        Settings.changeHomeCurrency(to: code)
        newHome = nil
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return String(localized: "\(version) (\(build))")
    }
}
