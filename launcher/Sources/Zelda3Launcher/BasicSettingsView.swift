import LauncherCore
import SwiftUI

/// The basic settings: the style (Modern, Classic widescreen, Classic or Custom), the 3D look,
/// music, Link's look and the controls. Advanced opens every setting; a change there to a setting
/// a style manages makes the style Custom.
struct BasicSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsStore.self) private var store
    private let music = CloudMusic.shared
    private let sprites = CloudSprites.shared

    var body: some View {
        let current = store.currentPreset
        VStack(spacing: 0) {
            Form {
                Section("Style") {
                    ForEach(Preset.allCases) { preset in
                        StyleRow(title: preset.title, summary: preset.summary,
                                 badge: preset == .default ? "Default" : nil,
                                 isSelected: current == preset) { store.apply(preset) }
                    }
                    StyleRow(title: "Custom",
                             summary: current == nil
                                ? "Your own mix of settings. Change them in Advanced, or choose a style above to start again from it."
                                : "Change any setting in Advanced to make your own mix.",
                             isSelected: current == nil) { model.advancedPane = .modern }
                }
                Section("Picture") {
                    Toggle(isOn: Binding(get: { store.diorama }, set: { store.diorama = $0 })) {
                        Text("3D look")
                        Text("The world leans back like a small model on a table, with shadows and soft edges. Hearts, text and menus stay flat and sharp. Works with every style.")
                    }
                    .disabled(!store.hasDiorama && !store.diorama)
                    Toggle(isOn: Binding(get: { store.smooth }, set: { store.smooth = $0 })) {
                        Text("120 frames a second")
                        Text("Everything moves in twice as many steps on a 120 Hz screen, such as a MacBook Pro's. The game keeps its normal speed. It uses more power.")
                    }
                }
                Section("Music") {
                    Toggle(isOn: Binding(get: { store.musicMode != nil }, set: { music.turn($0, in: store) })) {
                        Text("Orchestral music")
                        Text(music.status(store))
                    }
                    Toggle(isOn: Binding(get: { music.isShared }, set: { music.share($0, from: store) })) {
                        Text("Share with iPad and Apple TV")
                        Text(music.shareStatus(store))
                    }
                    .disabled(!music.isShared && (store.musicMode == nil || store.musicFiles.all.isEmpty))
                }
                .task { music.update(store) }
                Section("Character") {
                    LabeledContent {
                        HStack {
                            Picker("Link's look", selection: Binding(get: { store.spriteNow }, set: { store.spriteNow = $0 })) {
                                ForEach(store.spriteChoices, id: \.value) { Text($0.label).tag($0.value) }
                            }
                            .labelsHidden()
                            Button("Add…") { chooseFile(["zspr"], for: SettingsStore.sprite, in: store) }
                        }
                    } label: {
                        Text("Link's look")
                        Text("Add a .zspr file for a custom sprite.")
                    }
                    Toggle(isOn: Binding(get: { sprites.isShared }, set: { sprites.share($0, from: store) })) {
                        Text("Sync sprites with iCloud")
                        Text(sprites.status(store))
                    }
                }
                Section("Controls") {
                    LabeledContent("Keys and buttons") {
                        HStack {
                            Button("Keyboard…") { model.advancedPane = .settings(.keyMap) }
                            Button("Gamepad…") { model.advancedPane = .settings(.gamepadMap) }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("Advanced…") { model.advancedPane = .modern }
                    .help("Every setting: the features one by one, window, rendering, sound, keys and gamepad")
                Spacer()
                Text("The game waits, and goes on where it was.").foregroundStyle(.secondary)
                Button("Done") { model.close() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(minWidth: 580, minHeight: 480)
    }
}

/// One style: a radio mark, its name and what it turns on.
private struct StyleRow: View {
    let title: String
    let summary: String
    var badge: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.headline)
                        if let badge {
                            Text(badge)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
