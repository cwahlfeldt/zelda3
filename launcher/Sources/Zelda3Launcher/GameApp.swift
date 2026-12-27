import AppKit
import GameMode
import LauncherCore
import SwiftUI

/// The app: it gets the game's folder ready, runs the game in this process, and shows the settings
/// over the game. There is no window before the game, but for the first start with no ROM.
///
/// The game has the main thread and its own loop (`main` in `src/main.c`), so nothing here calls
/// `NSApplication.run`. While a window of the app's own shows, `pump` runs the events.
@MainActor
final class GameApp: NSObject, NSApplicationDelegate {
    static let shared = GameApp()
    private var model: AppModel!
    private var gameRuns = false
    private var quits = false
    private var settingsWanted = false
    private var settingsOpen = false
    private let tests = TestRun()

    // MARK: From the start to the end

    func run() -> Never {
        let app = NSApplication.shared
        // SDL2 sets these when it makes the application itself. Without the second, macOS shows the
        // state of a killed app's windows, and the next app opens none.
        UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false, "ApplePersistenceIgnoreState": true])
        app.setActivationPolicy(.regular)
        app.delegate = self
        app.mainMenu = makeMenu()
        app.finishLaunching()
        app.activate()
        guard GameMode_IsInside() else { stop("This app has no game inside.", "launcher/build-app.sh builds the one that has.") }
        guard let install = findFolder() else { stop("The app is damaged.", "It has no zelda3.ini.") }
        do {
            try install.prepare()
            if !install.isBundled {
                UserDefaults.standard.set(install.folder.path(percentEncoded: false), forKey: Self.folderKey)
            } else if TestRun.argument("--data-folder") == nil, let old = UserDefaults.standard.string(forKey: Self.folderKey) {
                try install.bringAlong(from: GameInstall(folder: URL(filePath: old, directoryHint: .isDirectory)))
            }
            if !install.canPlay, let rom = TestRun.argument("--rom").map({ URL(filePath: $0) }) ?? GameInstall.rom(in: .main) {
                _ = try install.copyRom(rom)
            }
        } catch {
            stop("The app could not get the game's folder ready.", error.localizedDescription)
        }
        if !install.canPlay { askForRom(install) }

        GameCloud.isOff = !TestRun.maySync
        model = AppModel(install: install, syncs: TestRun.maySync)
        if !tests.onlyReads { model.store.prepareForGame(screenRate: NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60) }
        guard FileManager.default.changeCurrentDirectoryPath(install.folder.path(percentEncoded: false)) else {
            stop("The app cannot open the game's folder.", install.folder.path(percentEncoded: false))
        }
        syncSaves("Getting your saves from iCloud…")

        gameRuns = true
        model.saves.gameStarts()
        let result = GameMode_Run()
        gameRuns = false  // from now on Quit ends the app at once
        if result != 0 { stop("The game could not start.", "It ended with the code \(result).") }
        syncSaves("Giving your saves to iCloud…")
        exit(0)
    }

    private static let folderKey = "gameFolder"

    private func findFolder() -> GameInstall? {
        // `--folder <path>` opens another source folder, and `--data-folder <path>` keeps the
        // game's files there, not in ~/Library/Application Support/Zelda3. For testing.
        if let path = TestRun.argument("--folder") { return GameInstall(folder: URL(filePath: path, directoryHint: .isDirectory)) }
        if let path = TestRun.argument("--data-folder") {
            return GameInstall.bundled(in: .main, folder: URL(filePath: path, directoryHint: .isDirectory))
        }
        return GameInstall.sourceFolder(above: Bundle.main.executableURL) ?? GameInstall.bundled(in: .main)
    }

    /// Waits for the sync, but not for long: a slow iCloud must not keep the player from the game.
    private func syncSaves(_ text: String) {
        var done = false
        model.saves.sync { done = true }
        let limit = Date(timeIntervalSinceNow: 10)
        pump(until: { done }, limit: Date(timeIntervalSinceNow: 0.6))
        guard !done else { return }
        let window = makeWindow(WaitView(text: text), title: "Zelda3")
        window.makeKeyAndOrderFront(nil)
        pump(until: { done }, limit: limit)
        window.orderOut(nil)
    }

    private func askForRom(_ install: GameInstall) {
        var done = false
        let window = makeWindow(SetupView(install: install) { done = true }, title: "Zelda3")
        window.closes = { exit(0) }
        window.makeKeyAndOrderFront(nil)
        tests.setupShows(window)
        pump(until: { done })
        window.orderOut(nil)
    }

    private func stop(_ title: String, _ text: String) -> Never {
        fputs("\(title) \(text)\n", stderr)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
        exit(1)
    }

    // MARK: The settings over the game

    /// The game's loop asks this each frame.
    func wantsSettings() -> Bool {
        defer { settingsWanted = false }
        return settingsWanted || tests.wantsSettings()
    }

    /// Shows the settings until the player closes them. The game's loop waits here, so the game
    /// stands still. True when the settings file changed: the game then starts again in place.
    func showSettings() -> Bool {
        let game = NSApp.windows.first { $0.isVisible && $0.className == "SDLWindow" }
        let store = model.store
        store.reloadIfChangedOnDisk()
        let before = store.document
        var done = false
        let window = makeWindow(SettingsRoot().environment(model).environment(store), title: "Settings")
        model.advancedPane = nil
        model.close = { done = true }
        window.closes = { done = true }
        window.setContentSize(SettingsRoot.basicSize)
        window.center(over: game)
        window.makeKeyAndOrderFront(nil)
        settingsOpen = true
        tests.settingsShow(model, window)
        pump(until: { done || self.quits }) { event in
            // A click on the game closes the settings, as a touch beside them does on the iPad.
            guard let game, event.window === game, event.type == .leftMouseDown, window.attachedSheet == nil,
                  game.contentLayoutRect.contains(event.locationInWindow) else { return true }
            done = true
            return false
        }
        // End text editing, so a value that is still in a text field gets saved.
        window.makeFirstResponder(nil)
        model.keyCapture.end()
        pump(until: { false }, limit: Date(timeIntervalSinceNow: 0.05))
        settingsOpen = false
        window.orderOut(nil)
        game?.makeKeyAndOrderFront(nil)
        // The button that closed the settings or opened them is still down. The game must not take
        // it as a new press: A on the start menu's Settings entry would open them again.
        pump(until: { (GameMode_PadButton().map { $0.pointee } ?? 0) == 0 }, limit: Date(timeIntervalSinceNow: 1))
        GameMode_DropPresses()
        store.reloadIfChangedOnDisk()
        return !quits && store.document != before
    }

    // MARK: Windows and events

    private func makeWindow(_ view: some View, title: String) -> PanelWindow {
        let window = PanelWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // It also shows over the game in full screen, which has a space of its own.
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        let controller = NSHostingController(rootView: view)
        controller.sceneBridgingOptions = [.title, .toolbars]
        window.contentViewController = controller
        window.title = title
        window.center()
        return window
    }

    /// Runs the app's events until `done`. An event goes on to its window when `passes` is true.
    private func pump(until done: () -> Bool, limit: Date = .distantFuture, passes: (NSEvent) -> Bool = { _ in true }) {
        while !done(), Date() < limit {
            autoreleasepool {
                let next = min(limit, Date(timeIntervalSinceNow: 0.02))
                if let event = NSApp.nextEvent(matching: .any, until: next, inMode: .default, dequeue: true), passes(event) {
                    NSApp.sendEvent(event)
                }
                NSApp.updateWindows()
            }
        }
    }

    // MARK: The menus

    private func makeMenu() -> NSMenu {
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let item = NSMenuItem()
            item.submenu = NSMenu(title: title)
            items.forEach(item.submenu!.addItem)
            return item
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, to target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        let main = NSMenu()
        main.addItem(menu("Zelda3", [
            item("About Zelda3", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(openSettings), ",", to: self),
            .separator(),
            item("Hide Zelda3", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Zelda3", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(menu("Edit", [
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        let window = menu("Window", [
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        main.addItem(window)
        NSApp.windowsMenu = window.submenu
        return main
    }

    @objc private func openSettings() {
        settingsOpen ? model.close() : (settingsWanted = true)
    }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(openSettings) || gameRuns
    }

    // MARK: The application's delegate

    /// The game quits by itself, so that its autosave runs.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard gameRuns, !quits else { quits = true; return gameRuns ? .terminateCancel : .terminateNow }
        quits = true
        GameMode_Quit()
        return .terminateCancel
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

/// A window of the app's own: Escape closes it.
final class PanelWindow: NSWindow, NSWindowDelegate {
    var closes: () -> Void = {}

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        delegate = self
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        closes()
        return false
    }

    func center(over other: NSWindow?) {
        guard let area = other?.frame ?? NSScreen.main?.visibleFrame else { return center() }
        setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
        // Not past the edges of the screen, when the game is in a small window near one.
        if let screen = other?.screen { setFrame(constrainFrameRect(frame, to: screen), display: false) }
    }
}

// The game's side of these is in src/main.c.
@_cdecl("Host_WantsSettings") public func hostWantsSettings() -> Bool { MainActor.assumeIsolated { GameApp.shared.wantsSettings() } }
@_cdecl("Host_Settings") public func hostSettings() -> Bool { MainActor.assumeIsolated { GameApp.shared.showSettings() } }
