import AppKit
import LauncherCore
import SwiftUI

/// The window of the settings: the basic settings, or the advanced ones in their place.
struct SettingsRoot: View {
    static let basicSize = NSSize(width: 600, height: 640)
    static let advancedSize = NSSize(width: 940, height: 700)
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.advancedPane == nil { BasicSettingsView().navigationTitle("Settings") } else { AdvancedView() }
        }
        .onChange(of: model.advancedPane == nil) { _, basic in
            guard let window = NSApp.windows.first(where: { $0 is PanelWindow && $0.isVisible }) else { return }
            let (size, old) = (basic ? Self.basicSize : Self.advancedSize, window.frame)
            window.setContentSize(size)
            window.setFrameOrigin(NSPoint(x: old.midX - window.frame.width / 2, y: old.midY - window.frame.height / 2))
        }
    }
}

/// The advanced settings: every setting, plus the game's files.
private struct AdvancedView: View {
    @Environment(AppModel.self) private var model
    @Environment(SettingsStore.self) private var store

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.advancedPane) {
                Section("Settings") {
                    ForEach(IniSection.allCases) { section in
                        Label(section.title, systemImage: section.symbol)
                            .badge(store.modifiedCount(in: section))
                            .tag(AdvancedPane.settings(section))
                        if section == .features {
                            Label("Modern", systemImage: "wand.and.stars")
                                .badge(store.modifiedCount(of: SettingsSchema.modern))
                                .tag(AdvancedPane.modern)
                        }
                    }
                }
                Section("Game") {
                    Label("Files", systemImage: "folder").tag(AdvancedPane.files)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            switch model.advancedPane {
            case .files:
                FilesView()
            case .settings(let section):
                SettingsPane(section: section).id(section)
            case .modern:
                ModernPane()
            case nil:
                EmptyView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { model.advancedPane = nil } label: { Label("Basic Settings", systemImage: "chevron.left") }
                    .help("Back to the basic settings")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Done") { model.close() }
                    .help("Close the settings and go on with the game (Esc)")
            }
        }
        .frame(minWidth: 780, minHeight: 540)
    }
}
