import PanelerCore
import SwiftUI

/// Shortcuts that move the window you're using to the next or previous
/// display. The same `paneler shortcuts set` and `paneler move --display next`
/// the CLI runs.
struct DisplayMovesCard: View {
    @ObservedObject var model: Model

    var body: some View {
        DSSection("Move between displays") {
            ForEach(Action.displayMoves, id: \.self) { action in
                ActionShortcutRow(model: model, action: action)
            }
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text(model.screens.count < 2
                     ? "Only one display is connected now, so these shortcuts have nowhere to go yet."
                     : "Sends the window you're using to the next or previous display, left to right. It keeps its place and its share of the screen, so a left half stays a left half.")
                if let e = model.lastError { Note(text: e, isError: true) }
                CommandHint(command: "paneler shortcuts set next-display ctrl+opt+cmd+right")
            }
        }
    }
}

struct ActionShortcutRow: View {
    @ObservedObject var model: Model
    let action: Action
    @State private var recording = false

    var body: some View {
        let problem = model.problem(action.hotKeyID, shortcut: model.config.shortcuts[action.rawValue])
        SettingRow(title: action.name) {
            HStack(spacing: DS.Space.space2) {
                if problem != nil { StatusBadge(.warn, "Taken") }
                KeyRecorder(shortcut: model.config.shortcuts[action.rawValue], recording: $recording) { result in
                    switch result {
                    case .set(let s): model.run("shortcuts.set", ["action": .string(action.rawValue), "shortcut": .string(s)])
                    case .clear: model.run("shortcuts.clear", ["action": .string(action.rawValue)])
                    case .invalid(let message): model.lastError = message
                    }
                }
            }
        }
        .help(problem ?? "Click, then press the shortcut. Escape cancels, Delete clears. Same as `paneler shortcuts set \(action.rawValue) <keys>`.")
    }
}
