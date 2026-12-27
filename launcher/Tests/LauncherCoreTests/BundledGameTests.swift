import Foundation
import Testing
@testable import LauncherCore

/// The one-app build: the game inside the app's own program, its files in Application Support.
@Suite("One-app build")
struct BundledGameTests {
    /// A fake app with `Contents/Resources/zelda3.ini`, in a new temporary folder.
    private func makeApp(withIni: Bool = true, withRom: Bool = false) throws -> (app: Bundle, root: URL) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "zelda3-bundle-\(UUID().uuidString)", directoryHint: .isDirectory)
        let contents = root.appending(path: "Zelda3.app/Contents", directoryHint: .isDirectory)
        try fm.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try fm.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
        let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>test.\(UUID().uuidString)</string>
            <key>CFBundleExecutable</key><string>Zelda3Launcher</string>
            </dict></plist>
            """
        try plist.write(to: contents.appending(path: "Info.plist"), atomically: true, encoding: .utf8)
        if withIni {
            try "[General]\r\nAutosave = 0\r\n".write(to: contents.appending(path: "Resources/zelda3.ini"), atomically: true, encoding: .utf8)
        }
        if withRom { try Data("rom".utf8).write(to: contents.appending(path: "Resources/zelda3.sfc")) }
        return (try #require(Bundle(url: root.appending(path: "Zelda3.app"))), root)
    }

    @Test func keepsItsFilesInTheAppsOwnFolder() throws {
        let (app, root) = try makeApp()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "Support/Zelda3", directoryHint: .isDirectory)
        let install = try #require(GameInstall.bundled(in: app, folder: folder))
        #expect(install.isBundled)
        #expect(install.templateIni == folder.standardizedFileURL.appending(path: "zelda3.ini"))
        #expect(!GameInstall(folder: folder).isBundled)
    }

    /// Only `build-app.sh --rom` puts a ROM in the app.
    @Test func findsTheRomOfTheOwnersApp() throws {
        let (app, root) = try makeApp()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(GameInstall.rom(in: app) == nil)
        let (own, ownRoot) = try makeApp(withRom: true)
        defer { try? FileManager.default.removeItem(at: ownRoot) }
        #expect(GameInstall.rom(in: own)?.lastPathComponent == "zelda3.sfc")
    }

    @Test func anAppWithNoIniHasNoFolder() throws {
        let (app, root) = try makeApp(withIni: false)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(GameInstall.bundled(in: app) == nil)
    }

    @Test func prepareMakesTheFolderAndKeepsTheTemplateCurrent() throws {
        let (app, root) = try makeApp()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "Support/Zelda3", directoryHint: .isDirectory)
        let install = try #require(GameInstall.bundled(in: app, folder: folder))
        let shipped = try Data(contentsOf: try #require(install.bundledIni))

        try install.prepare()
        #expect(try Data(contentsOf: install.templateIni) == shipped)
        var isFolder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: install.saves.path(percentEncoded: false), isDirectory: &isFolder))
        #expect(isFolder.boolValue)

        // A template from an older app is replaced. Your settings file is not touched.
        try "old".write(to: install.templateIni, atomically: true, encoding: .utf8)
        try "[General]\r\nAutosave = 1\r\n".write(to: install.userIni, atomically: true, encoding: .utf8)
        try install.prepare()
        #expect(try Data(contentsOf: install.templateIni) == shipped)
        #expect(try String(contentsOf: install.userIni, encoding: .utf8) == "[General]\r\nAutosave = 1\r\n")
    }

    @Test func prepareCopiesTheShadersAndKeepsThePlayersOwn() throws {
        let (app, root) = try makeApp()
        defer { try? FileManager.default.removeItem(at: root) }
        let install = try #require(GameInstall.bundled(in: app, folder: root.appending(path: "Support/Zelda3")))
        let inApp = app.bundleURL.appending(path: "Contents/Resources/shaders", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inApp, withIntermediateDirectories: true)
        try "new".write(to: inApp.appending(path: "diorama.glslp"), atomically: true, encoding: .utf8)
        func text(_ name: String) throws -> String {
            try String(contentsOf: install.folder.appending(path: "shaders/\(name)"), encoding: .utf8)
        }

        try install.prepare()
        #expect(try text("diorama.glslp") == "new")

        // A copy from an older app is replaced. A shader the player added stays.
        try "old".write(to: install.folder.appending(path: "shaders/diorama.glslp"), atomically: true, encoding: .utf8)
        try "mine".write(to: install.folder.appending(path: "shaders/crt.glsl"), atomically: true, encoding: .utf8)
        try install.prepare()
        #expect(try text("diorama.glslp") == "new")
        #expect(try text("crt.glsl") == "mine")
    }

    @Test func onlyAnAppInsideTheRepoUsesTheRepo() throws {
        let (app, root) = try makeApp()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(GameInstall.sourceFolder(above: app.bundleURL.appending(path: "Contents/MacOS/Zelda3Launcher")) == nil)
        #expect(GameInstall.sourceFolder(above: nil) == nil)

        let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let dev = try #require(GameInstall.sourceFolder(above: repo.appending(path: "launcher/build/Zelda3.app/Contents/MacOS/Zelda3Launcher")))
        #expect(!dev.isBundled)
        #expect(dev.folder == repo.standardizedFileURL)
    }

    /// The app moved from the repo to another place, so it changes from the repo to its own folder.
    @Test func bringsTheSavesAndSettingsAlongOnce() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "zelda3-along-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        let old = GameInstall(folder: root.appending(path: "old", directoryHint: .isDirectory))
        let new = GameInstall(folder: root.appending(path: "new", directoryHint: .isDirectory))
        try fm.createDirectory(at: old.saves, withIntermediateDirectories: true)
        try fm.createDirectory(at: old.folder.appending(path: "sprites"), withIntermediateDirectories: true)
        func write(_ text: String, _ url: URL) throws { try text.write(to: url, atomically: true, encoding: .utf8) }
        func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        try write("old save", old.saves.appending(path: "save0.sav"))
        try write("other", old.saves.appending(path: "notes.txt"))
        try write("old settings", old.userIni)
        try write("sprite", old.folder.appending(path: "sprites/a.zspr"))
        try write("not to copy", old.folder.appending(path: "zelda3_assets.dat"))

        try new.bringAlong(from: old)
        #expect(read(new.saves.appending(path: "save0.sav")) == "old save")
        #expect(read(new.userIni) == "old settings")
        #expect(read(new.folder.appending(path: "sprites/a.zspr")) == "sprite")
        #expect(read(new.saves.appending(path: "notes.txt")) == nil)
        #expect(!new.hasGameData)
        // The old folder keeps its files.
        #expect(read(old.saves.appending(path: "save0.sav")) == "old save")
        #expect(read(old.userIni) == "old settings")

        // The next starts change nothing: the new folder has its own save now.
        try write("new save", new.saves.appending(path: "save0.sav"))
        try fm.removeItem(at: new.userIni)
        try write("older slot", old.saves.appending(path: "save1.sav"))
        try new.bringAlong(from: old)
        #expect(read(new.saves.appending(path: "save0.sav")) == "new save")
        #expect(read(new.saves.appending(path: "save1.sav")) == nil)
        #expect(read(new.userIni) == nil)

        // An old folder that is gone is no error.
        try GameInstall(folder: root.appending(path: "third")).bringAlong(from: GameInstall(folder: root.appending(path: "gone")))
    }
}
