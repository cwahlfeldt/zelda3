import AppKit
import GameMode
import LauncherCore
import Observation

/// A pane of the advanced settings.
enum AdvancedPane: Hashable {
    case files
    case settings(IniSection)
    case modern
}

/// What the settings over the game show.
@MainActor @Observable
final class AppModel {
    let install: GameInstall
    let store: SettingsStore
    let saves: SaveKeeper
    let keyCapture = KeyCapture()
    /// The pane of the advanced settings. Nil while the basic settings show.
    var advancedPane: AdvancedPane?
    /// Closes the settings. The game goes on, with the new settings when they changed.
    @ObservationIgnored var close: () -> Void = {}

    init(install: GameInstall, syncs: Bool) {
        self.install = install
        store = SettingsStore(install: install)
        saves = SaveKeeper(install: install, isOn: syncs)
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Opens the companion API's page once the game runs again: it serves nothing while it stands still.
    func openPage(_ url: URL) {
        close()
        Task {
            try? await Task.sleep(for: .seconds(2))
            NSWorkspace.shared.open(url)
        }
    }
}

/// Keeps the saves the same as in iCloud (`SaveSync`): before the game starts and after it ended.
@MainActor @Observable
final class SaveKeeper {
    /// What the last sync did, for the Files pane. Nil before the first sync.
    private(set) var note: String?
    /// True when the last sync did not work.
    private(set) var failed = false
    @ObservationIgnored private let install: GameInstall
    @ObservationIgnored private let isOn: Bool
    /// iCloud keeps its folder current on this Mac only while this watches it.
    @ObservationIgnored private var cloudWatch: NSMetadataQuery?
    /// When the game started. Until then, and for a minute more, a newer save from iCloud goes in
    /// the game. Later the player plays on from the save that is here.
    @ObservationIgnored private var started: Date?
    /// True while a sync for news of the iCloud folder waits or runs, and true when more news
    /// came in that time: the sync that runs can be past the file the news is about.
    @ObservationIgnored private var newsSync = false
    @ObservationIgnored private var newsAgain = false

    init(install: GameInstall, isOn: Bool) {
        self.install = install
        self.isOn = isOn
    }

    /// Syncs the saves, the character sprites and the game data. `done` is true at the end.
    func sync(done: @escaping @MainActor () -> Void) {
        guard isOn else { return done() }
        if cloudWatch == nil { cloudWatch = SaveSync.watchCloud { [weak self] in self?.syncForNews() } }
        CloudSprites.shared.update(install)
        GameCloud.share(install.assets) { fputs("iCloud: \($0)\n", stderr) }
        Task {
            await sync()
            done()
        }
    }

    func gameStarts() { started = .now }

    private func syncForNews() {
        if let started, started.timeIntervalSinceNow < -60 { return }
        guard !newsSync else { newsAgain = true; return }
        newsSync = true
        Task {
            repeat {
                newsAgain = false
                if await sync(), started != nil { GameMode_LoadSaves() }
            } while newsAgain
            newsSync = false
        }
    }

    /// Returns true when a save here changed.
    @discardableResult private func sync() async -> Bool {
        let report = await SaveSync.runAll(saves: install.saves)
        failed = !report.available || report.problem != nil
        note = if !report.available {
            "Not available. Sign in to iCloud on this Mac."
        } else {
            report.problem ?? "Saves synced at \(Date.now.formatted(date: .omitted, time: .shortened))"
                + (report.changed.isEmpty ? "" : ", \(report.changed.count) newer from iCloud")
        }
        fputs("iCloud: \(note!)\n", stderr)
        return !report.changed.isEmpty
    }
}
