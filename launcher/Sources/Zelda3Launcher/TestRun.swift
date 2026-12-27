import AppKit
import LauncherCore
import SwiftUI

/// Development aids, for a test with no click. The app draws its windows itself, so a picture
/// needs no Screen Recording permission.
///
/// - `--snapshot <folder>`: saves the first screen as a PNG when it shows. Else it opens the
///   settings over the game, saves them and each advanced pane, and quits. It changes no setting.
/// - `--sync`: only with this, a test run syncs with iCloud, for a test of the sync itself.
/// - `--change <Section.Key=Value>`, any number of times: opens the settings over the game,
///   changes that one setting and closes them, 3 seconds after the game started or went on.
@MainActor
final class TestRun {
    private let folder = argument("--snapshot").map { URL(filePath: $0, directoryHint: .isDirectory) }
    private var changes = arguments("--change")
    private var next: Date?

    /// `--snapshot` changes no setting.
    var onlyReads: Bool { folder != nil }

    /// A test must stay away from the player's saves in iCloud: with any of these options the app
    /// syncs only when `--sync` asks for it. An ad-hoc signature is no protection, because such an
    /// app can still reach iCloud Drive.
    static var maySync: Bool {
        let arguments = Set(ProcessInfo.processInfo.arguments)
        return arguments.contains("--sync")
            || arguments.isDisjoint(with: ["--folder", "--data-folder", "--rom", "--snapshot", "--change"])
    }

    static func argument(_ flag: String) -> String? { arguments(flag).first }

    private static func arguments(_ flag: String) -> [String] {
        let all = ProcessInfo.processInfo.arguments
        return zip(all, all.dropFirst()).filter { $0.0 == flag }.map(\.1)
    }

    /// The game's loop asks this each frame.
    func wantsSettings() -> Bool {
        guard folder != nil || !changes.isEmpty else { return false }
        if next == nil { next = Date(timeIntervalSinceNow: 3) }
        guard next! < .now else { return false }
        next = nil
        return true
    }

    func setupShows(_ window: NSWindow) {
        guard let folder else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            Self.save(window, to: folder.appending(path: "setup.png"))
            exit(0)
        }
    }

    func settingsShow(_ model: AppModel, _ window: NSWindow) {
        if let folder {
            Task {
                await Self.savePanes(model, window, to: folder)
                NSApp.terminate(nil)
            }
        } else if !changes.isEmpty {
            let parts = changes.removeFirst().split(separator: "=", maxSplits: 1).map(String.init)
            Task {
                try? await Task.sleep(for: .seconds(1))
                if let setting = SettingsSchema.all.first(where: { $0.id == parts[0] }), parts.count == 2 {
                    print("change: \(parts[0]) from \(model.store.value(setting)) to \(parts[1])")
                    model.store.set(setting, to: parts[1])
                } else {
                    print("change: no setting \(parts[0])")
                }
                fflush(stdout)
                model.close()
            }
        }
    }

    private static func savePanes(_ model: AppModel, _ window: NSWindow, to folder: URL) async {
        try? await Task.sleep(for: .seconds(1))
        save(window, to: folder.appending(path: "settings.png"))
        await saveEnd(of: window, in: window, to: folder.appending(path: "settings-end.png"))
        let panes: [(String, AdvancedPane, CGFloat)] = IniSection.allCases.map { section in
            let height: CGFloat = switch section {
            case .keyMap: 2100
            case .features: 1000
            case .graphics: 1150
            case .gamepadMap: 760
            default: 860
            }
            return (section.rawValue.lowercased(), .settings(section), height)
        } + [("modern", .modern, 1500), ("files", .files, 700)]
        for (name, pane, height) in panes {
            model.advancedPane = pane
            try? await Task.sleep(for: .milliseconds(100))
            window.setContentSize(NSSize(width: 980, height: height))
            try? await Task.sleep(for: .milliseconds(700))
            save(window, to: folder.appending(path: "advanced-\(name).png"))
            await saveEnd(of: window, in: window, to: folder.appending(path: "advanced-\(name)-end.png"))
        }
    }

    /// Scrolls `view` to its end and saves `window`, when `view` is shorter than what it shows.
    private static func saveEnd(of view: NSWindow?, in window: NSWindow, to url: URL) async {
        guard let scroll = tallScrollView(in: view?.contentView) else { return }
        let document = scroll.documentView!
        let end = document.isFlipped ? document.frame.height - scroll.contentView.bounds.height : 0
        scroll.contentView.scroll(to: NSPoint(x: 0, y: end))
        scroll.reflectScrolledClipView(scroll.contentView)
        try? await Task.sleep(for: .milliseconds(500))
        save(window, to: url)
    }

    /// The first scroll view whose content is taller than what it shows.
    private static func tallScrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scroll = view as? NSScrollView, let document = scroll.documentView,
           document.frame.height > scroll.contentView.bounds.height + 1 {
            return scroll
        }
        for child in view.subviews {
            if let found = tallScrollView(in: child) { return found }
        }
        return nil
    }

    private static func save(_ window: NSWindow, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? render(window)?.representation(using: .png, properties: [:])?.write(to: url)
        print("snapshot: \(url.path(percentEncoded: false))")
    }

    private static func render(_ window: NSWindow) -> NSBitmapImageRep? {
        // The frame view holds the title bar and toolbar as well as the content.
        guard let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }
}
