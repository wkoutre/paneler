import AppKit
import PanelerCore
import SwiftUI

// What each step gives the person to act on: the same controls, running the
// same commands, as the page the step's feature lives on. The switches below
// have no default case, so a control or status named in Tour/tour.json that
// isn't drawn here stops the build (docs/tour.md).

/// A step's card: its status and control, or its picture.
struct TourControlCard: View {
    let step: TourStep
    @ObservedObject var model: Model
    @ObservedObject var tour: TourModel
    let actions: AppActions

    var body: some View {
        Group {
            if let figure = step.figure {
                TourFigureView(figure: figure)
            } else if let control = step.control {
                TourControlView(control: control, status: step.status, model: model, actions: actions)
                    .frame(maxWidth: TourLayout.column)
            }
        }
    }
}

/// A step's picture, for a step with nothing to set.
struct TourFigureView: View {
    let figure: TourFigure

    var body: some View {
        switch figure {
        case .ideas:
            HStack(alignment: .top, spacing: DS.Space.space3) {
                idea("Positions", "A place for a window, like the left half, with a shortcut.",
                     [Rect(x: 0, y: 0, w: 80, h: 100)])
                idea("Per display", "Each position knows where to go on each display, at any resolution.",
                     [Rect(x: 100, y: 0, w: 60, h: 100)])
                idea("Press again", "Press a shortcut again to move to its next place.",
                     [Rect(x: 0, y: 0, w: 107, h: 100), Rect(x: 0, y: 0, w: 53, h: 100)])
            }
            // As tall as the tallest card's words, all three the same height.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: TourLayout.wideColumn)
        }
    }

    func idea(_ title: String, _ text: String, _ frames: [Rect]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            FrameMap(display: Rect(x: 0, y: 0, w: 160, h: 100), frames: frames, width: DS.scaled(146))
            Text(title).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
            Text(text).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.space3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelCard()
    }
}

/// Whether what a step is about is done yet, as a word and a colour.
struct TourStatusBadge: View {
    let probe: TourProbe
    @ObservedObject var model: Model

    var body: some View {
        switch probe {
        case .accessibility: model.accessibility ? StatusBadge(.ok, "Allowed") : StatusBadge(.fail, "Not allowed yet")
        case .openAtLogin: model.openAtLogin ? StatusBadge(.ok, "On") : StatusBadge(.warn, "Off")
        }
    }
}

struct TourControlView: View {
    let control: TourControl
    let status: TourProbe?
    @ObservedObject var model: Model
    let actions: AppActions
    @ObservedObject private var updater = Updater.shared
    @State private var chosen: Set<String> = ["halves", "maximize"]
    @State private var message: String?

    var body: some View {
        switch control {
        case .allowAccessibility:
            Card {
                header("Move windows")
                if !model.accessibility {
                    Text("In System Settings › Privacy & Security › Accessibility, turn on Paneler. This page updates by itself.")
                        .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Button("Open Accessibility Settings") {
                        model.promptForAccessibility()
                        model.openAccessibilitySettings()
                    }
                    .buttonStyle(.dsPrimary)
                }
            }
        case .readyMade:
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                DSSection {
                    ForEach(Presets.all, id: \.id) { set in
                        let have = hasAll(set)
                        HStack(spacing: DS.Space.space3) {
                            Toggle(isOn: Binding(get: { have || chosen.contains(set.id) },
                                                 set: { if $0 { chosen.insert(set.id) } else { chosen.remove(set.id) } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(set.name).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                                    Text(set.summary).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .toggleStyle(.dsCheckbox)
                            .disabled(have)
                            Spacer()
                            if have { StatusBadge(.ok, "Added") }
                            KeyCaps(shortcut: set.positions.first?.shortcut)
                        }
                    }
                }
                VStack(spacing: DS.Space.space2) {
                    Button("Add These", action: addPresets).disabled(toAdd.isEmpty)
                    if let message { Note(text: message) }
                }
                .frame(maxWidth: .infinity)
            }
        case .newPosition:
            Card {
                Text("Save one window's place").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                Text("Nothing is saved until you press Save. Your positions are on the Positions page, with their shortcuts and every place they know.")
                    .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                Button("New Position…", action: actions.newPosition)
            }
        case .openAtLogin:
            Card {
                Toggle(isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) })) {
                    HStack(spacing: DS.Space.space2) {
                        Text("Open Paneler at login").font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                        statusBadge
                    }
                }
            }
        case .agentSetup:
            Card {
                Text("1. Install the command").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                Button("Install the paneler Command") { model.installCommand { message = $0 } }
                if let message { Note(text: message) }
                HStack(spacing: DS.Space.space2) {
                    Text("2. Give your agent this").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                    Spacer(minLength: DS.Space.space2)
                    CopyButton(title: "Copy Prompt", text: AgentsPane.prompt)
                    Button("Open Agents") { actions.showSettings(.agents) }
                }
                Quote(text: AgentsPane.prompt)
            }
        case .installSkill:
            Card {
                AgentSkillRows(model: model)
                Button("Open Agents") { actions.showSettings(.agents) }
            }
            .onAppear { model.refreshSkill() }
        case .saveLayout:
            Card {
                Text("Arrange your windows, then save them").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                Text(model.config.layouts.isEmpty
                     ? "You have no layouts yet. Saving shows every window it will remember before anything is saved."
                     : "You have \(model.config.layouts.count) layout\(model.config.layouts.count == 1 ? "" : "s"). Saving can update one of them or make a new one.")
                    .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: DS.Space.space2) {
                    Button("Save Current Windows…") { model.beginSavingLayout() }.buttonStyle(.dsPrimary)
                    Button("Open Layouts") { actions.showSettings(.layouts) }
                }
            }
        case .saveLayoutShortcut:
            Card {
                ActionShortcutRow(model: model, action: .saveLayout)
                if let e = model.lastError { Note(text: e, isError: true) }
            }
        case .hintsShortcut:
            Card {
                ActionShortcutRow(model: model, action: .showHints)
                Text("Shift on the last letter clicks with the mouse instead. Escape closes the hints.")
                    .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary).fixedSize(horizontal: false, vertical: true)
                if let e = model.lastError { Note(text: e, isError: true) }
            }
        case .folderJump:
            Card {
                FolderJumpToggle(model: model)
                if model.config.folders.isEnabled { ActionShortcutRow(model: model, action: .chooseFolder) }
                if let e = model.lastError { Note(text: e, isError: true) }
                Button("Open Folders") { actions.showSettings(.folders) }
            }
        case .agentControls:
            Card {
                Text("Ask your agent to try it").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                CommandHint(command: "paneler ui list --app Finder")
                CommandHint(command: "paneler ui press \"New Folder\" --app Finder")
                Button("Open Keyboard Hints") { actions.showSettings(.hints) }
            }
        case .displayMoveShortcuts:
            Card {
                ForEach(Action.displayMoves, id: \.self) { action in
                    ActionShortcutRow(model: model, action: action)
                }
                if let e = model.lastError { Note(text: e, isError: true) }
            }
        case .nameDisplays:
            Card {
                ForEach(model.displays.filter(\.connected)) { row in
                    HStack {
                        Text(row.label).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                        Spacer()
                        if let key = row.key { Text(key).font(DS.TextStyle.code).foregroundStyle(DS.Palette.textSecondary) }
                        else { StatusBadge(.warn, "No name yet") }
                    }
                }
                Button("Name Displays…") { actions.showSettings(.displays) }
            }
        case .dropZones:
            Card {
                Toggle("Snap windows you drop at an edge or on a zone", isOn: Binding(
                    get: { model.config.zones.isEnabled },
                    set: { model.run("zones.set", ["enabled": .bool($0)]) }))
                Button("Choose What Each Edge Does…") { actions.showSettings(.zones) }
            }
        case .restoreOnDrag:
            Card {
                Toggle("Give a snapped window its old size back when you drag it away", isOn: Binding(
                    get: { model.config.zones.restoresOnDrag },
                    set: { model.run("zones.set", ["restore": .bool($0)]) }))
            }
        case .textSize:
            Card {
                SettingRow(title: "Text size") {
                    DSPicker(accessibility: "Text size",
                             selection: Binding(get: { model.textSize }, set: { model.setTextSize($0) }),
                             options: TextSize.allCases, title: \.title)
                        .frame(width: DS.scaled(170))
                }
            }
        case .snapAnimation:
            Card {
                Toggle("Animate windows as they snap", isOn: Binding(
                    get: { model.config.animation.isEnabled },
                    set: { model.run("animation.set", ["enabled": .bool($0)]) }))
                Button("Choose Duration and Style…") { actions.showSettings(.general) }
            }
        case .updates:
            Card {
                if updater.isAvailable {
                    Toggle("Check for updates every hour", isOn: Binding(
                        get: { updater.checksAutomatically },
                        set: { model.run("updates.set", ["checks": .bool($0)], reload: false) }))
                    Toggle("Install updates automatically", isOn: Binding(
                        get: { updater.installsAutomatically },
                        set: { model.run("updates.set", ["install": .bool($0)], reload: false) }))
                } else {
                    Text("This copy of Paneler doesn't update itself (a development build).")
                        .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
                }
            }
        case .syncFolder:
            Card {
                Text("Settings folder").foregroundStyle(DS.Palette.textSecondary)
                Text((model.settingsFolder.path as NSString).abbreviatingWithTildeInPath).font(DS.TextStyle.code).foregroundStyle(DS.Palette.text)
                    .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                Button("Choose Folder…") { model.chooseSyncFolder() }
            }
        case .openHealth:
            Card {
                if let health = model.health {
                    HStack {
                        Text(health.worst == .ok ? "Everything works" : "\(health.needsFixing) to look at")
                            .font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                        Spacer()
                        StatusBadge(health.worst, health.worst == .ok ? "OK" : health.worst == .warn ? "Worth fixing" : "Needs fixing")
                    }
                }
                Button("Open Health") { actions.showSettings(.health) }
            }
            .onAppear { model.checkHealth() }
        case .importBTT:
            Card {
                Button("Import from BTT…") { model.importBTT { message = $0 } }
                if let message { Note(text: message) }
            }
        }
    }

    @ViewBuilder var statusBadge: some View {
        if let status { TourStatusBadge(probe: status, model: model) }
    }

    func header(_ title: String) -> some View {
        HStack {
            Text(title).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
            Spacer()
            statusBadge
        }
    }

    /// Every position of the set is already in paneler.json.
    func hasAll(_ set: Presets.Set) -> Bool {
        set.positions.allSatisfy { p in model.config.position(p.id) != nil }
    }

    var toAdd: [String] { Presets.all.filter { chosen.contains($0.id) && !hasAll($0) }.map(\.id) }

    func addPresets() {
        model.run("positions.presets.add", ["sets": .array(toAdd.map { .string($0) })], showsErrors: false) { result in
            switch result {
            case .success(let any):
                let n = ((any as? [String: Any])?["added"] as? [Any])?.count ?? 0
                message = n == 0 ? "You already have these." : "Added \(n) position\(n == 1 ? "" : "s"). Try one now: click any window and press its shortcut."
            case .failure(let f): message = f.guiText
            }
        }
    }
}
