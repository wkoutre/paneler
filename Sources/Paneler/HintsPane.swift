import PanelerCore
import SwiftUI

/// Keyboard hints: the shortcut that shows them, how they work, and the same
/// controls for agents (`paneler ui`).
struct HintsPane: View {
    @ObservedObject var model: Model

    var body: some View {
        PageHeader(title: "Keyboard Hints",
                   subtitle: "Press a shortcut and every button, link and field in the window you're using gets a short label. Type a label to click it, without the mouse.")
        DSSection(nil) {
            ActionShortcutRow(model: model, action: .showHints)
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("Typing a label clicks that control for you, so it works in every app and page. Escape, a click or the shortcut again closes the hints.")
                if let e = model.lastError { Note(text: e, isError: true) }
                CommandHint(command: "paneler shortcuts set show-hints ctrl+opt+space")
            }
        }
        DSSection("For your agent") {
            Text("Coding agents read the same controls as text, without a screenshot: each one's label, kind and place. They press one by its label, or type into a field, with the same permission Paneler already has.")
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space1) {
                CommandHint(command: "paneler ui list --app Mail")
                CommandHint(command: "paneler ui press \"Send\" --app Mail")
                CommandHint(command: "paneler ui type \"Hello\" --into \"Subject\" --app Mail")
            }
        }
        DSSection("Browsers and Electron apps") {
            Text("Chrome, Brave, Arc, Dia, Edge and apps like Slack or VS Code show their pages to Paneler only when asked. Paneler asks while it reads them and turns it off again when the hints close.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
