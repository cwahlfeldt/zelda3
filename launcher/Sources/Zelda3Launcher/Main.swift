import Foundation
import LauncherCore

/// The app is the game: it starts in `GameApp`, which shows the settings over the game.
@main
enum Main {
    @MainActor static func main() {
        // For testing `GameCloud` with no click. Each prints what it did.
        // `--cloud-game-data put <file>` or `get <file>`: gives the file to iCloud, or writes it from iCloud.
        // `--cloud-saves <folder> <zone>`: syncs a folder of saves with a zone in CloudKit.
        // `--cloud-music on|off|share|unshare|look <folder> <zone>`: the switches for the music
        // tracks of a game folder, with a zone in CloudKit.
        // `--cloud-sprites on|off|look <folder> <zone>`: the switch for the character sprites.
        // `--cloud-forget <zone>`: removes the zone.
        let arguments = CommandLine.arguments
        let test: (() async throws -> Any)? = switch Array(arguments.dropFirst()) {
        case let a where a.count == 3 && a[0] == "--cloud-game-data" && a[1] == "put": { try await GameCloud.put(URL(filePath: a[2])) }
        case let a where a.count == 3 && a[0] == "--cloud-game-data" && a[1] == "get": { try await GameCloud.get(URL(filePath: a[2])) }
        case let a where a.count == 3 && a[0] == "--cloud-saves": {
            try await GameCloud.syncSaves(URL(filePath: a[1]), zone: a[2]).map { "changed in the folder: \($0)" } ?? "noAccount"
        }
        case let a where a.count == 4 && a[0] == "--cloud-music": {
            let store = SettingsStore(install: GameInstall(folder: URL(filePath: a[2], directoryHint: .isDirectory)))
            let music = CloudMusic(zone: a[3])
            let end = {
                var last = ""
                while music.busy {
                    try await Task.sleep(for: .milliseconds(20))
                    let now = music.isShared ? music.shareStatus(store) : music.status(store)
                    if now != last { print("  \(now)"); last = now }
                }
            }
            // As the settings screen does when it opens.
            music.update(store)
            try await end()
            switch a[1] {
            case "on", "off": music.turn(a[1] == "on", in: store)
            case "share", "unshare": music.share(a[1] == "share", from: store)
            default: break
            }
            try await end()
            return "music: \(music.status(store))\nshare: \(music.isShared) \(music.shareStatus(store))"
        }
        case let a where a.count == 4 && a[0] == "--cloud-sprites": {
            let store = SettingsStore(install: GameInstall(folder: URL(filePath: a[2], directoryHint: .isDirectory)))
            let sprites = CloudSprites(zone: a[3])
            if a[1] == "look" { sprites.update(store.install) } else { sprites.share(a[1] == "on", from: store) }
            while sprites.busy { try await Task.sleep(for: .milliseconds(20)) }
            return "sprites: \(sprites.isShared) \(sprites.status(store))\nlook: \(store.spriteNow), of \(store.spriteChoices.map(\.label))"
        }
        case let a where a.count == 2 && a[0] == "--cloud-forget": { try await GameCloud.forget(zone: a[1]); return "removed" }
        default: nil
        }
        if let test {
            Task {
                do {
                    print(try await test())
                    exit(0)
                } catch {
                    print(error)
                    exit(1)
                }
            }
            dispatchMain()
        }
        GameApp.shared.run()
    }
}
