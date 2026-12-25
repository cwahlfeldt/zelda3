import Foundation
import Testing
@testable import LauncherCore

/// The Android app (`android/`) is written in Kotlin, so it cannot use this package. It reads the
/// settings, the styles and the button names from `settings.json`, which this test makes.
/// After a change to the schema: `UPDATE_ANDROID_SETTINGS=1 swift test --filter AndroidSettings`.
struct AndroidSettingsTests {
    /// Settings that do nothing on Android: the app draws full screen in its own way and stands
    /// still when it is not in front, and it has no way to get music packs.
    private static let unused: Set<String> = [
        "General.DisplayPerfInTitle", "Graphics.Fullscreen", "Graphics.IgnoreAspectRatio",
        "Graphics.OutputMethod", "Features.CompanionApi",
        "Sound.EnableMSU", "Sound.ResumeMSU", "Sound.MSUVolume",
    ]

    private struct File: Encodable {
        var settings: [Item]
        var panes: [Pane]
        var presets: [Style]
        var managed: [String]
        var snesButtons: [String]
        var gamepadButtons: [Option]
    }
    private struct Item: Encodable {
        var section, key, label, kind, builtIn: String
        var help: String?
        var numericOnly: Bool?
        var choices: [Option]?
        var needs: [Requirement]?
    }
    private struct Requirement: Encodable { var setting, text: String }
    private struct Option: Encodable { var value, label: String }
    private struct Pane: Encodable { var title: String; var groups: [Group] }
    private struct Group: Encodable { var name: String; var settings: [String] }
    /// `on`: what a style turns on, with the value that it writes for one that was off.
    private struct Style: Encodable { var title, summary: String; var on: [String: String] }

    private static func kind(_ setting: Setting) -> String? {
        switch setting.kind {
        case .toggle: "toggle"
        case .choice: "choice"
        case .aspectRatio: "aspectRatio"
        case .gamepad: "gamepad"
        default: nil
        }
    }

    private static func options(_ choices: [Choice]) -> [Option] { choices.map { Option(value: $0.value, label: $0.label) } }

    private static func item(_ setting: Setting) -> Item? {
        guard let kind = kind(setting) else { return nil }
        var item = Item(section: setting.section.rawValue, key: setting.key, label: setting.label, kind: kind,
                        builtIn: setting.builtInDefault, help: setting.help)
        if case .toggle(numericOnly: true) = setting.kind { item.numericOnly = true }
        if case .choice(let choices) = setting.kind { item.choices = options(choices) }
        if let needs = SettingsSchema.needs[setting.key] {
            item.needs = needs.map { Requirement(setting: "\($0.section.rawValue).\($0.key)", text: $0.text) }
        }
        return item
    }

    private static func pane(_ title: String, _ groups: [(name: String, settings: [Setting])]) -> Pane {
        Pane(title: title, groups: groups.compactMap { group in
            let ids = group.settings.filter { !unused.contains($0.id) && kind($0) != nil }.map(\.id)
            return ids.isEmpty ? nil : Group(name: group.name, settings: ids)
        })
    }

    private static func style(_ preset: Preset) -> Style {
        let written = preset.values { $0.builtInDefault }.filter { setting, value in
            setting.key == "ExtendedAspectRatio" ? AspectRatio(value).isWidescreen : SettingsSchema.isOn(setting, value)
        }
        return Style(title: preset.title, summary: preset.summary,
                     on: Dictionary(uniqueKeysWithValues: written.map { ($0.setting.id, $0.value) }))
    }

    @Test func theAndroidAppHasTheSameSettings() throws {
        let sections = [IniSection.general, .graphics, .sound, .features]
        let file = File(
            settings: SettingsSchema.all.compactMap(Self.item),
            panes: [Self.pane("Modern", SettingsSchema.modernGroups())]
                + sections.map { Self.pane($0.title, SettingsSchema.groups(in: $0)) },
            presets: Preset.allCases.map(Self.style),
            managed: Preset.managed.map(\.id),
            snesButtons: SettingsSchema.snesButtons,
            gamepadButtons: Self.options(GamepadButtons.all))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let made = try encoder.encode(file) + Data("\n".utf8)

        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../android/app/src/main/assets/settings.json").standardizedFileURL
        if ProcessInfo.processInfo.environment["UPDATE_ANDROID_SETTINGS"] != nil { try made.write(to: url) }
        #expect(try Data(contentsOf: url) == made, "Run: UPDATE_ANDROID_SETTINGS=1 swift test --filter AndroidSettings")
    }
}
