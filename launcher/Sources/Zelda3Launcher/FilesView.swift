import AppKit
import LauncherCore
import SwiftUI

/// The game's files, your settings file and your saves.
struct FilesView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsStore.self) private var store
    @State private var confirmRestore = false

    var body: some View {
        Form {
            if let error = store.lastError {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }
            Section("Game files") {
                StatusRow(ok: true, title: "Game folder", detail: abbreviated(store.install.folder)) {
                    Button("Show in Finder") { model.revealInFinder(store.install.folder) }
                }
                StatusRow(ok: store.install.hasGameData, title: "Game data",
                          detail: store.install.hasGameData ? "zelda3_assets.dat, made from your ROM" : "Missing. The game makes it from your ROM when it starts.") {}
            }
            Section("Your settings and saves") {
                StatusRow(ok: true, title: "Settings file", detail: settingsDetail) {
                    if store.hasUserFile {
                        Button("Show in Finder") { model.revealInFinder(store.install.userIni) }
                        Button("Restore Defaults…") { confirmRestore = true }
                    }
                }
                StatusRow(ok: true, title: "Save states", detail: savesDetail) {
                    Button("Show in Finder") { model.revealInFinder(store.install.saves) }
                }
                StatusRow(ok: !model.saves.failed, title: "iCloud",
                          detail: model.saves.note ?? "Your saves sync when you start and quit the game.") {}
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Files")
        .confirmationDialog("Restore all default settings?", isPresented: $confirmRestore) {
            Button("Move zelda3.user.ini to Trash", role: .destructive) { store.restoreAllDefaults() }
        } message: {
            Text("The game goes back to the settings in zelda3.ini. You can get your file back from the Trash.")
        }
    }

    private var settingsDetail: String {
        guard store.hasUserFile else { return "Using the defaults in zelda3.ini. Your first change creates zelda3.user.ini." }
        let changed = store.modifiedCount(of: SettingsSchema.all)
        let saved = store.lastSaved.map { " Saved \(dated($0))." } ?? ""
        return "zelda3.user.ini, \(changed) \(changed == 1 ? "setting" : "settings") changed from the defaults.\(saved)"
    }

    private var savesDetail: String {
        let count = store.install.saveCount
        return count == 0 ? "None yet. Shift+F1 to F10 saves a state while you play." : "\(count) in the saves folder"
    }

    private func dated(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private func abbreviated(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let path = url.path(percentEncoded: false)
        return path.hasPrefix(home) ? "~/" + path.dropFirst(home.count).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : path
    }
}

struct StatusRow<Actions: View>: View {
    let ok: Bool
    let title: String
    let detail: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            actions
        }
    }
}
