import Foundation

/// A zelda3 game folder. It holds `zelda3.ini`, `zelda3_assets.dat`, the saves and
/// your settings, and the game runs with it as its current folder.
///
/// The Mac app has the game in its own program. There are two kinds of folders for it:
/// - The app's own: `~/Library/Application Support/Zelda3`. `zelda3.ini` and the shaders come
///   from the app's `Contents/Resources`.
/// - A source folder: the repo checkout, for the app in `launcher/build`.
public struct GameInstall: Equatable, Sendable {
    public let folder: URL
    /// The app's own `zelda3.ini`, which `prepare()` copies into the folder, with the `shaders`
    /// folder beside it. Nil for a source folder, which has its own.
    public let bundledIni: URL?

    public init(folder: URL, bundledIni: URL? = nil) {
        self.folder = folder.standardizedFileURL
        self.bundledIni = bundledIni?.standardizedFileURL
    }

    /// The app's own folder, not a source folder.
    public var isBundled: Bool { bundledIni != nil }

    /// Where the app keeps the game's files.
    public static var applicationSupportFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Zelda3", directoryHint: .isDirectory)
    }

    /// The app's own game folder. Nil when the bundle has no `zelda3.ini` (`swift run`).
    public static func bundled(in bundle: Bundle, folder: URL = applicationSupportFolder) -> GameInstall? {
        bundle.url(forResource: "zelda3", withExtension: "ini").map { GameInstall(folder: folder, bundledIni: $0) }
    }

    /// The ROM inside an app that `build-app.sh --rom` made for its owner only.
    public static func rom(in bundle: Bundle) -> URL? {
        bundle.url(forResource: "zelda3", withExtension: "sfc")
    }

    /// For the app's own folder: makes the folder and puts the app's `zelda3.ini` and shaders in
    /// it, because the game reads them from its current folder. A copy that differs (from an
    /// older app) is replaced; the app never writes `zelda3.ini`. Other files in `shaders`
    /// are the player's and stay. A source folder needs nothing.
    public func prepare() throws {
        guard let bundledIni else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: saves, withIntermediateDirectories: true)
        try Self.copy(bundledIni, to: templateIni)
        let shaders = bundledIni.deletingLastPathComponent().appending(path: "shaders", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: shaders.path(percentEncoded: false)) else { return }
        let copies = folder.appending(path: "shaders", directoryHint: .isDirectory)
        try fm.createDirectory(at: copies, withIntermediateDirectories: true)
        for shader in try fm.contentsOfDirectory(at: shaders, includingPropertiesForKeys: nil) {
            try Self.copy(shader, to: copies.appending(path: shader.lastPathComponent))
        }
    }

    /// Writes the file only when the copy is missing or differs.
    private static func copy(_ file: URL, to copy: URL) throws {
        let data = try Data(contentsOf: file)
        if (try? Data(contentsOf: copy)) != data { try data.write(to: copy, options: .atomic) }
    }

    /// The default settings that ship with the game. The app never writes it.
    public var templateIni: URL { folder.appending(path: "zelda3.ini") }
    /// Your settings. When it exists, the game reads it instead of `zelda3.ini`.
    public var userIni: URL { folder.appending(path: "zelda3.user.ini") }
    public var assets: URL { folder.appending(path: "zelda3_assets.dat") }
    public var saves: URL { folder.appending(path: "saves") }

    public var rom: URL? {
        ["zelda3.sfc", "zelda3.smc"].map { folder.appending(path: $0) }.first {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
        }
    }

    /// Copies the saves, the settings and the sprites of an older game folder, for an app that
    /// moved out of the source folder. Does nothing when this folder has a save or settings.
    /// The old folder stays as it is.
    public func bringAlong(from old: GameInstall) throws {
        let fm = FileManager.default
        guard old.folder != folder, saveCount == 0, !Self.exists(userIni) else { return }
        try fm.createDirectory(at: saves, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: old.saves.path(percentEncoded: false))) ?? [] where SaveSync.isSave(name) {
            let copy = saves.appending(path: name)
            if !Self.exists(copy) { try fm.copyItem(at: old.saves.appending(path: name), to: copy) }
        }
        for name in ["zelda3.user.ini", "sprites"] {
            let (from, to) = (old.folder.appending(path: name), folder.appending(path: name))
            if Self.exists(from), !Self.exists(to) { try fm.copyItem(at: from, to: to) }
        }
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    public static func isSourceFolder(_ url: URL) -> Bool {
        exists(url.appending(path: "zelda3.ini")) && exists(url.appending(path: "src/zelda_rtl.c"))
    }

    /// The source folder above `start`: the app lives in `launcher/build` inside the repo.
    public static func sourceFolder(above start: URL?) -> GameInstall? {
        guard var url = start?.standardizedFileURL else { return nil }
        for _ in 0..<6 {
            url.deleteLastPathComponent()
            if isSourceFolder(url) { return GameInstall(folder: url) }
            if url.path == "/" { break }
        }
        return nil
    }

    // MARK: Status

    /// The game made its data from the ROM.
    public var hasGameData: Bool { Self.exists(assets) }

    public var saveCount: Int {
        (try? FileManager.default.contentsOfDirectory(atPath: saves.path(percentEncoded: false)))?
            .filter { $0.hasSuffix(".sav") }.count ?? 0
    }

    /// Shows a path relative to the game folder when it is inside it.
    public func relativePath(for url: URL) -> String {
        let base = folder.path(percentEncoded: false)
        let path = url.standardizedFileURL.path(percentEncoded: false)
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }
}
