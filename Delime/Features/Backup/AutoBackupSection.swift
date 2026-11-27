import DelimeCore
import OSLog
import SwiftData
import SwiftUI

/// Backup and data → Automatic backup (Tally §5.28 adapted): on with a folder, the last backup, a
/// failure in words, and "Back up now". Turning it on opens the folder picker.
struct AutoBackupSection: View {
    @Environment(\.modelContext) private var context
    /// Observed here, so the section follows backups made on activation or in the background.
    @AppStorage(Settings.Key.autoBackup) private var stored: Data?
    @State private var choosesFolder = false
    @State private var working = false
    @State private var cantUseFolder = false
    @State private var saves = 0
    @State private var alreadyThere: Date?

    private var state: AutoBackupState? { stored.flatMap { try? JSONDecoder().decode(AutoBackupState.self, from: $0) } }

    var body: some View {
        Section {
            Toggle("Automatic backup", isOn: Binding(
                get: { state != nil },
                set: { on in if on { choosesFolder = true } else { Settings.autoBackup = nil } }
            ))
            .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder], onCompletion: choose)
            if let state {
                Button { choosesFolder = true } label: {
                    LabeledContent {
                        HStack(spacing: Spacing.s) {
                            Text(place(of: state))
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    } label: {
                        Text("Folder").foregroundStyle(Color.primary)
                    }
                }
                .accessibilityLabel(Text("Folder"))
                .accessibilityValue(Text(place(of: state)))
                .accessibilityHint(Text("Choose another folder"))
                LabeledContent("Last backup") {
                    if let last = state.lastSuccess { Text(Self.relative(last).capitalizedFirst) } else { Text("Not yet") }
                }
                if let failed = state.lastFailure {
                    Button { choosesFolder = true } label: {
                        HStack {
                            Label {
                                Text("Couldn’t back up \(Self.relative(failed)). Choose the folder again.")
                                    .foregroundStyle(Color.primary)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(CategoryPalette.fill(1))
                            }
                            Spacer()
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .tint(.primary)
                    .accessibilityHint(Text("Choose another folder"))
                }
                Button {
                    Task { await backUpNow() }
                } label: {
                    LabeledContent {
                        if working { ProgressView() }
                    } label: {
                        Label("Back up now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(working)
            }
        } footer: {
            footer
        }
        .sensoryFeedback(.success, trigger: saves)
        .alert("Couldn’t use this folder. Choose another.", isPresented: $cantUseFolder) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder private var footer: some View {
        if let state {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if let alreadyThere, Calendar.current.isDateInToday(alreadyThere),
                   !(state.lastSuccess.map(Calendar.current.isDateInToday) ?? false) {
                    Text("Today’s backup is already in this folder. The next one is tomorrow.")
                }
                if !state.inCloud {
                    Text("This folder is only on this iPhone. Choose one in iCloud Drive so backups survive losing the phone.")
                }
                Text("Delime keeps the last 14 days and the first backup of each month for a year, with receipt photos in a Receipts folder beside them. To use one, tap Restore from backup.")
            }
        } else {
            Text("Delime saves a backup once a day, and when you leave the app after changes, in a folder you choose. Choose one in iCloud Drive so your trips survive deleting the app or losing the phone.")
        }
    }

    /// "Delime in iCloud Drive" or "Delime on this iPhone".
    private func place(of state: AutoBackupState) -> String {
        if state.inCloud {
            return state.folderName == "iCloud Drive" ? state.folderName : String(localized: "\(state.folderName) in iCloud Drive")
        }
        return String(localized: "\(state.folderName) on this iPhone")
    }

    /// "today at 09:12", "yesterday at 21:40", "14 Nov at 09:12" (the year only when it isn't this year).
    static func relative(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            formatter.doesRelativeDateFormatting = true
            formatter.formattingContext = .middleOfSentence
            return formatter.string(from: date)
        }
        let sameYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(sameYear ? .dateTime.day().month(.abbreviated).hour().minute()
                                       : .dateTime.day().month(.abbreviated).year().hour().minute())
    }

    private var ledger: Ledger { Ledger(context: context) }

    private func choose(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return cantUseFolder = true }
        Task {
            working = true
            defer { working = false }
            do {
                show(try await AutoBackup.turnOn(folder: url, ledger: ledger))
            } catch {
                Logger.backup.error("Backup folder not usable: \(error.localizedDescription, privacy: .public)")
                cantUseFolder = true
            }
        }
    }

    private func backUpNow() async {
        working = true
        show(await AutoBackup.backUp(ledger: ledger))
        working = false
    }

    private func show(_ outcome: AutoBackup.Outcome) {
        if outcome == .saved { saves += 1 }
        alreadyThere = outcome == .alreadyThere ? .now : nil
    }
}

extension String {
    /// "Today at 09:12" for a value on its own; the date text is lower-case for use mid-sentence.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
