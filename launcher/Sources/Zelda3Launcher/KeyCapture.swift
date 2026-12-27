import AppKit
import GameMode
import LauncherCore
import Observation

/// Records one key press or controller button for a binding. Only one binding records at a time.
///
/// - A normal key records with the Shift, Control, Option and Command keys held
///   (`Shift+F1`, `Cmd+=`). While a binding records, a Command shortcut does not
///   reach the menus.
/// - A modifier key on its own records when it is released, so it can still
///   start a combination (Select is Right Shift by default).
/// - Escape cancels.
/// - A controller button records only while `readPads` runs. The game stands still then, and does
///   not get the press.
@MainActor @Observable
final class KeyCapture {
    private(set) var activeID: String?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var commit: ((String) -> Void)?
    @ObservationIgnored private var pendingModifier: String?
    /// The binding wants a controller button, not a key.
    private var wantsPad = false
    private var padFound = false
    private var stickMoved = false

    /// What the binding that records shows.
    var prompt: String {
        if !wantsPad { return "Press a key…" }
        if !padFound { return "No controller found" }
        return stickMoved ? "The left stick always moves Link" : "Press a button…"
    }

    func begin(id: String, pad: Bool = false, commit: @escaping (String) -> Void) {
        end()
        activeID = id
        wantsPad = pad
        stickMoved = false
        self.commit = commit
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] event in
            // Local monitors run on the main thread. NSEvent is not Sendable,
            // so only a Bool crosses into the main-actor block.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated { self?.consumes(event) ?? false }
            return consumed ? nil : event
        }
    }

    func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        commit = nil
        pendingModifier = nil
        activeID = nil
    }

    /// Handles one event. Returns true when the event is used up here.
    private func consumes(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            end()
            return false

        case .keyDown:
            if event.isARepeat { return true }
            let flags = event.modifierFlags
            if event.keyCode == 53, flags.intersection([.shift, .control, .option, .command]).isEmpty {
                end()
                return true
            }
            if wantsPad { return false }
            let character = event.characters(byApplyingModifiers: [])
            guard let key = KeyNames.sdlName(keyCode: event.keyCode, character: character) else {
                NSSound.beep()
                return true
            }
            finish(KeyNames.binding(key: key, shift: flags.contains(.shift), control: flags.contains(.control),
                                    option: flags.contains(.option), command: flags.contains(.command)))
            return true

        case .flagsChanged:
            if wantsPad { return false }
            if event.keyCode == 57 {
                finish("CapsLock")
                return true
            }
            guard let name = KeyNames.modifiers[event.keyCode] else { return true }
            if Self.isPressed(event) {
                pendingModifier = name
            } else if pendingModifier == name {
                finish(name)
            }
            return true

        default:
            return false
        }
    }

    /// Reads the controllers until the task is cancelled.
    func readPads() async {
        var last: String?
        while !Task.isCancelled {
            let button = GameMode_PadButton().map { String(cString: $0) }
            defer { last = button }
            if padFound != (button != nil) { padFound = button != nil }
            if wantsPad, activeID != nil, let button, !button.isEmpty, last == "" {
                if button == "Stick" { stickMoved = true } else { finish(button) }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func finish(_ binding: String) {
        let commit = commit
        end()
        commit?(binding)
    }

    private static func isPressed(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        switch event.keyCode {
        case 56, 60: return flags.contains(.shift)
        case 59, 62: return flags.contains(.control)
        case 58, 61: return flags.contains(.option)
        case 54, 55: return flags.contains(.command)
        default: return false
        }
    }
}
