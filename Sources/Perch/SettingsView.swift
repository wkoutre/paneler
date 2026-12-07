import AppKit
import PerchCore
import SwiftUI

/// The one window: a sidebar of pages, each a title, one line, then cards.
/// Every change is an agent command, the same one the CLI runs.
struct SettingsView: View {
    @ObservedObject var model: Model
    let actions: AppActions

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model)
            Divider().overlay(DS.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.space4) {
                    Banners(model: model)
                    switch model.page {
                    case .positions: PositionsPane(model: model, actions: actions)
                    case .layouts: LayoutsPane(model: model)
                    case .displays: DisplaysPane(model: model)
                    case .health: HealthPane(model: model, actions: actions)
                    case .general: GeneralPane(model: model, actions: actions)
                    }
                }
                .padding(DS.space6)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(DS.ground)
        }
        .frame(minWidth: 720, minHeight: 520)
        .onAppear { model.checkHealth() }
    }
}

/// The pages, as SidebarItems: symbol in accent, the selected one on accent-tint.
struct Sidebar: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Page.allCases) { page in
                Button { model.page = page } label: {
                    HStack(spacing: DS.space2) {
                        Image(systemName: page.symbol).foregroundStyle(DS.accent).frame(width: 18)
                        Text(page.title).font(DS.body).foregroundStyle(DS.ink)
                        Spacer()
                        if page == .health, let health = model.health, health.worst != .ok {
                            StatusBadge(health.worst, "\(health.needsFixing)")
                        }
                    }
                    .padding(.horizontal, DS.space2)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .background(RoundedRectangle(cornerRadius: DS.radiusMd).fill(model.page == page ? DS.accentTint : Color.clear))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.page == page ? .isSelected : [])
            }
            Spacer()
        }
        .padding(DS.space3)
        .frame(width: 200)
        .background(DS.card)
    }
}

/// What the window asks the app to do: open the capture panel or the welcome.
struct AppActions {
    var newPosition: () -> Void
    var addPlace: (_ position: String, _ append: Bool) -> Void
    var showWelcome: () -> Void
}

/// Problems that stop Perch: permission, a broken perch.json, sync conflicts.
struct Banners: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: DS.space2) {
            if !model.accessibility {
                Banner(status: .fail, text: "Perch needs permission to move windows. Nothing snaps until it's allowed.",
                       button: "Open Accessibility Settings") {
                    model.promptForAccessibility()
                    model.openAccessibilitySettings()
                }
            }
            if let e = model.configError {
                Banner(status: .fail, text: "perch.json has a problem, so Perch is using the last version that worked: \(e)", button: "Show File") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.settingsFolder.appendingPathComponent("perch.json")])
                }
            }
            if !model.conflicts.isEmpty {
                Banner(status: .warn,
                       text: "Your sync service left a conflicting copy: \(model.conflicts.joined(separator: ", ")). Open both, keep what you want in perch.json, and delete the copy.",
                       button: "Show Files") {
                    NSWorkspace.shared.activateFileViewerSelecting(model.conflicts.map { model.settingsFolder.appendingPathComponent($0) })
                }
            }
        }
    }
}

// MARK: - Positions

struct PositionsPane: View {
    @ObservedObject var model: Model
    let actions: AppActions
    @State private var showPresets = false
    @State private var importMessage: String?

    var body: some View {
        PaneHeader(title: "Positions",
                   subtitle: "A position is a place for a window, with a keyboard shortcut. Press the shortcut and the window you're using moves there, on whichever display it's on.")
        HStack(spacing: DS.space2) {
            Button("New Position…", action: actions.newPosition).buttonStyle(.perchPrimary)
            Button("Ready-Made Positions…") { showPresets = true }
            Button("Import from BetterTouchTool…", action: importBTT)
                .help("Turns the window actions in a BetterTouchTool preset into positions, with their shortcuts. Same as `perch import btt`.")
        }
        if let m = importMessage {
            Text(m).font(DS.callout).foregroundStyle(DS.ink).textSelection(.enabled)
        }
        if let e = model.lastError {
            Text(e).font(DS.callout).foregroundStyle(DS.fail).textSelection(.enabled)
        }
        if model.config.positions.isEmpty {
            Card {
                Text("No positions yet").font(DS.headline)
                Text("Start with ready-made halves, thirds and quarters, or put a window where you want it and save that place as a position.")
                    .font(DS.body).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Ready-Made Positions…") { showPresets = true }
                    Button("New Position…", action: actions.newPosition)
                }
            }
        }
        ForEach(model.config.positions, id: \.id) { position in
            PositionCard(model: model, position: position, actions: actions)
        }
        Color.clear.frame(height: 1)
            .sheet(isPresented: $showPresets) { PresetsSheet(model: model) { showPresets = false } }
    }

    /// Picks an exported preset (BetterTouchTool › Presets › Export) and
    /// imports its window actions.
    func importBTT() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a preset you exported from BetterTouchTool (Presets › Export)."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            importMessage = "Couldn't read \(url.lastPathComponent)."
            return
        }
        model.run("import.btt", ["json": .string(text)], showsErrors: false) { result in
            switch result {
            case .success(let any):
                importMessage = PositionsPane.summary(any as? [String: Any] ?? [:])
            case .failure(let f):
                importMessage = f.text
            }
        }
    }

    static func summary(_ d: [String: Any]) -> String {
        let imported = (d["imported"] as? [[String: Any]]) ?? []
        let skipped = (d["skipped"] as? [[String: Any]]) ?? []
        var lines = ["Imported \(imported.count) position\(imported.count == 1 ? "" : "s")."]
        for a in (d["shortcuts"] as? [[String: Any]]) ?? [] {
            let name = (a["action"] as? String).flatMap(Action.init(rawValue:))?.name ?? (a["action"] as? String ?? "")
            lines.append("\(name) now has \(a["shortcut"] as? String ?? "") (from \(a["from"] as? String ?? "BetterTouchTool")).")
        }
        for i in imported {
            for note in (i["notes"] as? [String]) ?? [] { lines.append("\(i["from"] as? String ?? ""): \(note)") }
        }
        for s in skipped { lines.append("Skipped \(s["name"] as? String ?? ""): \(s["reason"] as? String ?? "")") }
        return lines.joined(separator: "\n")
    }
}

/// One position: name, shortcut, and where it puts a window on each display.
struct PositionCard: View {
    @ObservedObject var model: Model
    let position: Position
    let actions: AppActions
    @State private var expanded = false
    @State private var name = ""

    var body: some View {
        Card {
            HStack(spacing: DS.space2) {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(DS.headline)
                    .frame(maxWidth: 240)
                    .onSubmit { model.run("positions.rename", ["position": .string(position.id), "name": .string(name)]) }
                    .onAppear { name = position.name }
                    .onChange(of: position.name) { _, new in name = new }
                Spacer()
                ShortcutRecorder(model: model, position: position)
            }
            HStack(alignment: .top, spacing: DS.space4) {
                ForEach(model.screens, id: \.id) { screen in
                    let shown = PositionResolver.places(of: position, config: model.config, on: screen, displays: model.screens)
                    VStack(alignment: .leading, spacing: DS.space1) {
                        Button { if !shown.places.isEmpty { model.previewPlace(shown.places[0]) } } label: {
                            FrameMap(display: screen.frame, frames: shown.places)
                        }
                        .buttonStyle(.plain)
                        .help(shown.places.isEmpty ? "No place on this display yet." : "Show where it goes on this display")
                        Text(label(screen)).font(DS.caption).foregroundStyle(DS.muted)
                        if shown.places.count > 1 {
                            Text("Press again: \(shown.places.count) places").font(DS.caption).foregroundStyle(DS.muted)
                        } else if shown.scaled {
                            Text("Scaled from another display").font(DS.caption).foregroundStyle(DS.muted)
                        }
                    }
                }
                Spacer()
            }
            DisclosureGroup(isExpanded: $expanded) {
                PositionDetails(model: model, position: position, actions: actions)
                    .padding(.top, DS.space2)
            } label: {
                Text("Edit places").font(DS.callout).foregroundStyle(DS.accent)
                    .onTapGesture { withAnimation { expanded.toggle() } }
            }
        }
    }

    func label(_ screen: DisplayInfo) -> String {
        let row = model.displays.first { $0.displayID == screen.id }
        return "\(row?.label ?? (screen.name.isEmpty ? "Display \(screen.id)" : screen.name)) · \(screen.size)"
    }
}

/// The frames, in words and numbers, with the controls that change them.
struct PositionDetails: View {
    @ObservedObject var model: Model
    let position: Position
    let actions: AppActions

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space3) {
            if position.frames.isEmpty {
                Text("No places yet. Add one by putting a window where this position should be.")
                    .font(DS.body).foregroundStyle(DS.muted)
            }
            ForEach(Array(position.frames.enumerated()), id: \.offset) { index, frame in
                FrameRow(model: model, position: position, index: index, frame: frame)
            }
            HStack(spacing: DS.space2) {
                Button("Set From a Window…") { actions.addPlace(position.id, false) }
                    .help("Put a window where this position should be on its display, then save. Replaces the place on that display.")
                Button("Add Another Place…") { actions.addPlace(position.id, true) }
                    .help("Adds a second place on the same display. Pressing the shortcut again moves the window there.")
            }
            HStack(spacing: DS.space3) {
                Picker("Display", selection: Binding(
                    get: { position.display ?? "" },
                    set: { model.run("positions.set", ["position": .string(position.id), "display": .string($0.isEmpty ? "none" : $0)]) }
                )) {
                    Text("The window's own display").tag("")
                    ForEach(model.displays.compactMap(\.key), id: \.self) { key in
                        Text("Always \(model.displays.first { $0.key == key }?.label ?? key)").tag(key)
                    }
                }
                .frame(maxWidth: 280)
                Toggle("On other displays, scale a place to fit", isOn: Binding(
                    get: { position.fallback == .scale },
                    set: { model.run("positions.set", ["position": .string(position.id), "fallback": .string($0 ? "scale" : "none")]) }
                ))
            }
            HStack {
                Spacer()
                Button("Remove Position", role: .destructive) { model.run("positions.remove", ["position": .string(position.id)]) }
                    .foregroundStyle(DS.fail)
            }
        }
    }
}

struct FrameRow: View {
    @ObservedObject var model: Model
    let position: Position
    let index: Int
    let frame: FrameSpec
    @State private var x = ""
    @State private var y = ""
    @State private var w = ""
    @State private var h = ""

    var percent: Bool { frame.unit == .percent }

    var body: some View {
        HStack(spacing: DS.space2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(frame.display == FrameSpec.anyDisplay ? "Every display" : (model.displays.first { $0.key == frame.display }?.label ?? frame.display))
                    .font(DS.headline)
                Text([frame.size ?? "any resolution", percent ? "percent" : "points"].joined(separator: " · "))
                    .font(DS.caption).foregroundStyle(DS.muted)
            }
            .frame(width: 130, alignment: .leading)
            field("x", $x)
            field("y", $y)
            field("w", $w)
            field("h", $h)
            Picker("", selection: Binding(get: { frame.effectiveArea }, set: { save(area: $0) })) {
                Text("Whole display").tag(Area.full)
                Text("Below the menu bar").tag(Area.visible)
            }
            .frame(width: 160)
            .help("Whole display measures from the display's corner. Below the menu bar measures from under the menu bar and beside the Dock.")
            Button { model.preview(position.id, display: frame.display) } label: { Image(systemName: "eye") }
                .help("Show where this place is")
                .disabled(frame.display == FrameSpec.anyDisplay)
            Button { model.run("positions.frame.remove", ["position": .string(position.id), "index": .number(Double(index))]) } label: {
                Image(systemName: "minus.circle")
            }
            .help("Remove this place")
        }
        .onAppear(perform: fill)
        .onChange(of: frame) { _, _ in fill() }
    }

    func field(_ label: String, _ value: Binding<String>) -> some View {
        TextField(label, text: value)
            .font(DS.coordinate)
            .frame(width: 58)
            .multilineTextAlignment(.trailing)
            .onSubmit { save(area: frame.effectiveArea) }
    }

    func fill() {
        x = fmtNumber(frame.x); y = fmtNumber(frame.y); w = fmtNumber(frame.w); h = fmtNumber(frame.h)
    }

    /// Replaces this frame in place.
    func save(area: Area) {
        guard let nx = Double(x), let ny = Double(y), let nw = Double(w), let nh = Double(h) else {
            model.lastError = "x, y, w and h must be numbers."
            fill()
            return
        }
        var input: [String: JSONValue] = [
            "position": .string(position.id), "display": .string(frame.display),
            "x": .number(nx), "y": .number(ny), "w": .number(nw), "h": .number(nh), "area": .string(area.rawValue),
        ]
        if let s = frame.size { input["size"] = .string(s) }
        if let a = frame.anchor { input["anchor"] = .string(a.rawValue) }
        if let u = frame.unit { input["unit"] = .string(u.rawValue) }
        input["index"] = .number(Double(index))
        model.run("positions.frame.set", input)
    }
}

func fmtNumber(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
}

/// Click, then press the keys. Escape cancels, Delete clears.
struct ShortcutRecorder: View {
    @ObservedObject var model: Model
    let position: Position
    @State private var recording = false

    var body: some View {
        let problem = model.shortcutProblems[position.id]
        HStack(spacing: DS.space1) {
            if problem != nil { StatusBadge(.warn, "Taken") }
            KeyRecorder(shortcut: position.shortcut, recording: $recording) { result in
                switch result {
                case .set(let s): model.run("positions.shortcut.set", ["position": .string(position.id), "shortcut": .string(s)])
                case .clear: model.run("positions.shortcut.clear", ["position": .string(position.id)])
                case .invalid(let message): model.lastError = message
                }
            }
        }
        .help(problem ?? "Click, then press the shortcut. Escape cancels, Delete clears.")
    }
}

/// KeyCaps that record a new shortcut when clicked.
struct KeyRecorder: View {
    enum Result { case set(String), clear, invalid(String) }

    let shortcut: String?
    @Binding var recording: Bool
    let done: (Result) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button { recording ? stop() : start() } label: { KeyCaps(shortcut: shortcut, recording: recording) }
            .buttonStyle(.plain)
            .onDisappear(perform: stop)
    }

    func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 && flags.isEmpty { stop(); return nil } // Escape
            if (event.keyCode == 51 || event.keyCode == 117) && flags.isEmpty { // Delete
                done(.clear)
                stop()
                return nil
            }
            var mods: Shortcut.Modifiers = []
            if flags.contains(.control) { mods.insert(.control) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.shift) { mods.insert(.shift) }
            if flags.contains(.command) { mods.insert(.command) }
            do {
                done(.set(try Shortcut(keyCode: UInt32(event.keyCode), modifiers: mods).description))
            } catch let e as PerchError {
                done(.invalid(e.description))
            } catch {}
            stop()
            return nil
        }
    }

    func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// Ready-made sets, each added in one click.
struct PresetsSheet: View {
    @ObservedObject var model: Model
    let close: () -> Void
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            PaneHeader(title: "Ready-made positions",
                       subtitle: "Each works on every display, measured below the menu bar. Change any of them later.")
            ForEach(Presets.all, id: \.id) { set in
                let added = set.positions.filter { model.config.position($0.id) != nil }.count
                Card {
                    HStack {
                        Text(set.name).font(DS.headline)
                        Spacer()
                        if added == set.positions.count {
                            StatusBadge(.ok, "Added")
                        } else {
                            Button(added == 0 ? "Add" : "Add the Rest") { add(set.id) }
                        }
                    }
                    Text(set.summary).font(DS.callout).foregroundStyle(DS.muted)
                    HStack(spacing: DS.space3) {
                        ForEach(set.positions, id: \.id) { p in
                            VStack(alignment: .leading, spacing: DS.space1) {
                                FrameMap(display: Rect(x: 0, y: 0, w: 160, h: 100),
                                         frames: p.frames.prefix(1).map { $0.absolute(in: Rect(x: 0, y: 0, w: 160, h: 100)) }, width: 64)
                                Text(p.name).font(DS.caption)
                                KeyCaps(shortcut: p.shortcut).scaleEffect(0.85, anchor: .leading)
                            }
                        }
                    }
                }
            }
            if let message { Text(message).font(DS.callout).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.space6)
        .frame(width: 640)
        .background(DS.ground)
    }

    func add(_ id: String) {
        model.run("positions.presets.add", ["sets": .array([.string(id)])], showsErrors: false) { result in
            switch result {
            case .success(let any):
                let notes = ((any as? [String: Any])?["notes"] as? [String]) ?? []
                message = notes.isEmpty ? nil : notes.joined(separator: "\n")
            case .failure(let f):
                message = f.text
            }
        }
    }
}

// MARK: - Displays

struct DisplaysPane: View {
    @ObservedObject var model: Model

    var body: some View {
        PaneHeader(title: "Displays",
                   subtitle: "Name a display once and its positions follow it across docks, restarts and other Macs. Perch knows it by its id and serial number.")
        Card(padding: 0) {
            ForEach(Array(model.displays.enumerated()), id: \.element.id) { i, row in
                DisplayRowView(model: model, row: row)
                    .padding(DS.space3)
                if i < model.displays.count - 1 { Divider().overlay(DS.hairline) }
            }
        }
        DisplayMovesCard(model: model)
    }
}

struct DisplayRowView: View {
    @ObservedObject var model: Model
    let row: DisplayRow
    @State private var key = ""

    var body: some View {
        HStack(spacing: DS.space3) {
            if let screen = model.screens.first(where: { $0.id == row.displayID }) {
                FrameMap(display: screen.frame, frames: [], width: 56).opacity(0.9)
            } else {
                Image(systemName: row.builtin == true ? "laptopcomputer" : "display").font(.title2).foregroundStyle(DS.muted).frame(width: 56)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(DS.headline).foregroundStyle(row.connected ? DS.ink : DS.muted)
                Text([row.size, row.connected ? (row.main == true ? "main" : nil) : "not connected"].compactMap { $0 }.joined(separator: " · "))
                    .font(DS.caption).foregroundStyle(DS.muted)
            }
            Spacer()
            TextField("short name, e.g. studio", text: $key)
                .font(DS.coordinate)
                .frame(width: 220)
                .onSubmit(save)
                .onAppear { key = row.key ?? "" }
                .disabled(!row.connected && row.key == nil)
            if row.connected {
                Button(row.key == nil ? "Name" : "Rename", action: save)
            }
            if let k = row.key {
                Button("Forget") { model.run("displays.forget", ["display": .string(k), "force": .bool(true)]) }
                    .help("Forget this display and remove its places from every position.")
            }
        }
    }

    func save() {
        guard let id = row.displayID, !key.isEmpty else { return }
        model.run("displays.name", ["display": .string(String(id)), "as": .string(key)])
    }
}

// MARK: - Health

struct HealthPane: View {
    @ObservedObject var model: Model
    let actions: AppActions

    var body: some View {
        PaneHeader(title: "Health",
                   subtitle: "Everything that can stop a shortcut from working, and how to fix it. The same checks as `perch doctor`.")
        HStack {
            Button("Check Again") { model.checkHealth() }
            Spacer()
        }
        if let health = model.health {
            Card(padding: 0) {
                ForEach(Array(health.checks.enumerated()), id: \.offset) { i, check in
                    HealthRow(model: model, check: check, actions: actions).padding(DS.space3)
                    if i < health.checks.count - 1 { Divider().overlay(DS.hairline) }
                }
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

struct HealthRow: View {
    @ObservedObject var model: Model
    let check: HealthCheck
    let actions: AppActions

    var body: some View {
        HStack(alignment: .top, spacing: DS.space3) {
            VStack(alignment: .leading, spacing: DS.space1) {
                Text(check.title).font(DS.headline)
                Text(check.summary).font(DS.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if let fix = check.fix, check.status != .ok {
                    Text(fix).font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
                }
                if check.status != .ok {
                    HStack(spacing: DS.space2) {
                        if let fixIt = fixButton { Button(fixIt.0, action: fixIt.1) }
                        if let command = check.command {
                            Text(command).font(DS.coordinate).textSelection(.enabled)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(command, forType: .string)
                            }
                        }
                    }
                }
            }
            Spacer()
            StatusBadge(check.status, check.status == .ok ? "OK" : check.status == .warn ? "Worth fixing" : "Needs fixing")
        }
    }

    /// When the app can fix it itself, a button does.
    var fixButton: (String, () -> Void)? {
        switch check.id {
        case "accessibility": return ("Open Accessibility Settings", { model.promptForAccessibility(); model.openAccessibilitySettings() })
        case "login": return ("Open at Login", { model.setOpenAtLogin(true); model.checkHealth() })
        case "command": return ("Install the Command", { model.installCommand { _ in model.checkHealth() } })
        case "frames", "shortcuts": return ("Go to Positions", { model.page = .positions })
        case "displays": return ("Go to Displays", { model.page = .displays })
        default: return nil
        }
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var model: Model
    @ObservedObject private var updater = Updater.shared
    let actions: AppActions
    @State private var commandMessage: String?

    static let agentPrompt = """
    Set up Perch, my window manager, for me. Run `perch --llms` to learn its commands and `perch doctor` to see what needs fixing. \
    Then ask me how I like my windows arranged on each display, and create positions with shortcuts for me.
    """

    var body: some View {
        PaneHeader(title: "General", subtitle: "Startup, updates, sync between Macs, and your AI agent.")
        Card {
            Text("Startup").font(DS.headline)
            Toggle("Open Perch at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
            Text("Shortcuts only work while Perch is open.").font(DS.callout).foregroundStyle(DS.muted)
        }
        updatesCard
        Card {
            Text("Sync between Macs").font(DS.headline)
            Text("Pick a folder your sync service keeps (iCloud Drive, Dropbox, Google Drive, Box). perch.json moves there, and every Mac that picks the same folder shares your positions.")
                .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(model.settingsFolder.path).font(DS.coordinate).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Choose Folder…", action: chooseFolder)
                Button("This Mac Only") { model.run("sync.folder.reset") }
            }
        }
        Card {
            Text("Your AI agent").font(DS.headline)
            Text("Everything here is also a `perch` command, so an agent like Claude Code or Codex can set Perch up for you. Install the command, then give your agent this:")
                .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            Text(GeneralPane.agentPrompt)
                .font(DS.body).textSelection(.enabled)
                .padding(DS.space3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: DS.radiusMd).fill(DS.cardRaised))
            HStack {
                Button("Install the perch Command") { model.installCommand { commandMessage = $0 } }
                Button("Copy Prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(GeneralPane.agentPrompt, forType: .string)
                }
            }
            if let m = commandMessage { Text(m).textSelection(.enabled).font(DS.callout) }
            Text("Also: `perch skills add` installs Perch's skills for your agent, and `perch mcp add` adds Perch as an MCP server.")
                .font(DS.callout).foregroundStyle(DS.muted).textSelection(.enabled)
        }
        Card {
            Text("Getting started").font(DS.headline)
            Button("Show the Welcome Again", action: actions.showWelcome)
        }
    }

    /// The same `updates.*` commands as `perch updates`.
    @ViewBuilder var updatesCard: some View {
        Card {
            HStack {
                Text("Updates").font(DS.headline)
                Spacer()
                Text("Version \(updater.state.version)").font(DS.callout).foregroundStyle(DS.muted)
            }
            if updater.isAvailable {
                Toggle("Check for updates every hour", isOn: Binding(
                    get: { updater.checksAutomatically },
                    set: { model.run("updates.set", ["checks": .bool($0)], reload: false) }))
                Toggle("Install updates automatically", isOn: Binding(
                    get: { updater.installsAutomatically },
                    set: { model.run("updates.set", ["install": .bool($0)], reload: false) }))
                Text(updater.installsAutomatically
                     ? "Perch downloads updates in the background and restarts into them once nobody has used the Mac for two minutes, or when it quits. Your shortcuts keep working."
                     : "Perch asks before installing an update.")
                    .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let version = updater.readyVersion {
                        Button("Restart to Update to \(version)") { model.run("updates.install", reload: false) }
                    }
                    Button("Check Now") { model.run("updates.check", reload: false) }
                }
            } else {
                Text("This copy of Perch doesn't update itself (a development build).")
                    .font(DS.callout).foregroundStyle(DS.muted)
            }
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.run("sync.folder.set", ["path": .string(url.path)])
    }
}
