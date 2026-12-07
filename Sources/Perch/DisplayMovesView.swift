import PerchCore
import SwiftUI

/// Shortcuts that move the window you're using to the next or previous
/// display. The same `perch shortcuts set` and `perch move --display next`
/// the CLI runs.
struct DisplayMovesCard: View {
    @ObservedObject var model: Model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: DS.space1) {
                Text("Move between displays").font(DS.headline).foregroundStyle(DS.ink)
                Text("Sends the window you're using to the next or previous display, left to right. It keeps its place and its share of the screen, so a left half stays a left half.")
                    .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Action.allCases, id: \.self) { action in
                ActionShortcutRow(model: model, action: action)
            }
            if let e = model.lastError {
                Text(e).font(DS.callout).foregroundStyle(DS.fail).textSelection(.enabled)
            }
            if model.screens.count < 2 {
                Text("Only one display is connected now, so these shortcuts have nowhere to go yet.")
                    .font(DS.caption).foregroundStyle(DS.muted)
            }
        }
    }
}

struct ActionShortcutRow: View {
    @ObservedObject var model: Model
    let action: Action
    @State private var recording = false

    var body: some View {
        let problem = model.shortcutProblems[action.hotKeyID]
        HStack(spacing: DS.space2) {
            Text(action.name).font(DS.body).foregroundStyle(DS.ink)
            Spacer()
            if problem != nil { StatusBadge(.warn, "Taken") }
            KeyRecorder(shortcut: model.config.shortcuts[action.rawValue], recording: $recording) { result in
                switch result {
                case .set(let s): model.run("shortcuts.set", ["action": .string(action.rawValue), "shortcut": .string(s)])
                case .clear: model.run("shortcuts.clear", ["action": .string(action.rawValue)])
                case .invalid(let message): model.lastError = message
                }
            }
        }
        .help(problem ?? "Click, then press the shortcut. Escape cancels, Delete clears. Same as `perch shortcuts set \(action.rawValue) <keys>`.")
    }
}
