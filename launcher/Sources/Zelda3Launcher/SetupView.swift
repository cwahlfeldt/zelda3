import AppKit
import LauncherCore
import SwiftUI
import UniformTypeIdentifiers

/// The one screen before the game, at the first start of an app with no ROM inside.
struct SetupView: View {
    let install: GameInstall
    let done: () -> Void
    @State private var problem: String?

    var body: some View {
        TitleView {
            Text(problem ?? "Choose your own copy of \(RomCheck.title), as an .sfc or .smc file.\nThe game asks only this once.")
                .multilineTextAlignment(.center)
                .foregroundStyle(problem == nil ? .white.opacity(0.75) : Color(red: 1.0, green: 0.6, blue: 0.55))
                .fixedSize(horizontal: false, vertical: true)
            Button("Choose ROM…") { chooseRom() }
                .buttonStyle(GoldButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
        .dropDestination(for: URL.self) { files, _ in
            files.first.map(use)
            return !files.isEmpty
        }
    }

    private func chooseRom() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["sfc", "smc"].compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose your copy of \(RomCheck.title)."
        panel.prompt = "Use This ROM"
        if panel.runModal() == .OK, let url = panel.url { use(url) }
    }

    private func use(_ rom: URL) {
        do {
            switch try install.copyRom(rom) {
            case .valid: done()
            case .wrongVersion(let sha1): problem = "This is not the US version, so the game cannot use it.\nIts SHA-1 is \(sha1)."
            case .unreadable: problem = "This file cannot be read."
            }
        } catch {
            problem = "The app could not copy the ROM: \(error.localizedDescription)"
        }
    }
}

/// Shows while the app waits for iCloud.
struct WaitView: View {
    let text: String

    var body: some View {
        TitleView {
            ProgressView().controlSize(.small).tint(.white)
            Text(text).foregroundStyle(.white.opacity(0.75))
        }
    }
}

/// The game's title with `content` below it.
private struct TitleView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            TriforceEmblem().frame(width: 150, height: 132)
            Text("THE LEGEND OF ZELDA")
                .font(.system(size: 13, weight: .semibold))
                .tracking(7)
                .foregroundStyle(Theme.gold.opacity(0.85))
                .padding(.top, 26)
            Text("A Link to the Past")
                .font(.system(size: 44, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
                .padding(.top, 4)
            VStack(spacing: 18) { content }.padding(.top, 24)
        }
        .frame(width: 720, height: 460)
        .background {
            ZStack {
                LinearGradient(colors: [Theme.forestTop, Theme.forestBottom], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Theme.gold.opacity(0.16), .clear], center: UnitPoint(x: 0.5, y: 0.32), startRadius: 10, endRadius: 330)
            }
            .ignoresSafeArea()
        }
    }
}
