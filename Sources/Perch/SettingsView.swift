import AppKit
import PerchCore
import SwiftUI

/// The one window: Positions, Displays, General. Every change is an agent command.
struct SettingsView: View {
    @ObservedObject var model: Model

    var body: some View {
        TabView {
            PositionsPane(model: model).tabItem { Label("Positions", systemImage: "macwindow") }
            DisplaysPane(model: model).tabItem { Label("Displays", systemImage: "display.2") }
            GeneralPane(model: model).tabItem { Label("General", systemImage: "gearshape") }
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 460)
        .safeAreaInset(edge: .top) { Banners(model: model) }
    }
}

/// Problems that need you: permission, a broken perch.json, sync conflicts.
struct Banners: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 6) {
            if !model.accessibility {
                banner("Perch needs permission to move windows.", button: "Open Accessibility Settings") {
                    model.promptForAccessibility()
                    model.openAccessibilitySettings()
                }
            }
            if let e = model.configError {
                banner("perch.json has a problem, so Perch is using the last version that worked: \(e)", button: "Show File") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.settingsFolder.appendingPathComponent("perch.json")])
                }
            }
            if !model.conflicts.isEmpty {
                banner("Your sync service left a conflicting copy: \(model.conflicts.joined(separator: ", ")). Open both, keep what you want in perch.json, and delete the copy.",
                       button: "Show Files") {
                    NSWorkspace.shared.activateFileViewerSelecting(model.conflicts.map { model.settingsFolder.appendingPathComponent($0) })
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    func banner(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }
}

// MARK: - Positions

struct PositionsPane: View {
    @ObservedObject var model: Model
    @State private var newName = ""
    @State private var importMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Put a window where you want it, then save its position. Each position keeps one place per display.")
                .foregroundStyle(.secondary)
            List {
                ForEach(model.config.positions, id: \.id) { position in
                    PositionRow(model: model, position: position)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            HStack {
                TextField("New position name", text: $newName).frame(maxWidth: 220).onSubmit(add)
                Button("Add Position", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Import from BetterTouchTool…", action: importBTT)
                    .help("Turns the window actions in a BetterTouchTool preset into positions, with their shortcuts. Same as `perch import btt`.")
                Spacer()
                if let app = model.lastApp?.localizedName {
                    Text("Capture uses \(app)'s front window.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let m = importMessage {
                Text(m).font(.caption).textSelection(.enabled)
            }
            if let e = model.lastError {
                Text(e).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
        }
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
        for i in imported {
            for note in (i["notes"] as? [String]) ?? [] { lines.append("\(i["from"] as? String ?? ""): \(note)") }
        }
        for s in skipped { lines.append("Skipped \(s["name"] as? String ?? ""): \(s["reason"] as? String ?? "")") }
        return lines.joined(separator: "\n")
    }

    func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        model.run("positions.add", ["name": .string(name)]) { if case .success = $0 { newName = "" } }
    }
}

struct PositionRow: View {
    @ObservedObject var model: Model
    let position: Position
    @State private var expanded = false
    @State private var name = ""

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(position.frames.enumerated()), id: \.offset) { index, frame in
                    FrameRow(model: model, position: position, index: index, frame: frame)
                }
                HStack {
                    Button("Capture Front Window") { model.capture(into: position.id) }
                    Button("Add Another to Cycle") { model.capture(into: position.id, append: true) }
                        .help("Pressing the shortcut again moves the window to the next frame.")
                    Spacer()
                    Picker("Display", selection: Binding(
                        get: { position.display ?? "" },
                        set: { model.run("positions.set", ["position": .string(position.id), "display": .string($0)]) }
                    )) {
                        Text("Window's display").tag("")
                        ForEach(model.displays.compactMap(\.key), id: \.self) { Text("Always \($0)").tag($0) }
                    }
                    .frame(maxWidth: 220)
                    Toggle("Scale on other displays", isOn: Binding(
                        get: { position.fallback == .scale },
                        set: { model.run("positions.set", ["position": .string(position.id), "fallback": .string($0 ? "scale" : "none")]) }
                    ))
                    .help("On a display with no frame for this position, scale another display's frame to fit.")
                }
                HStack {
                    Spacer()
                    Button("Remove Position", role: .destructive) { model.run("positions.remove", ["position": .string(position.id)]) }
                }
            }
            .padding(.vertical, 6)
        } label: {
            HStack {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .onSubmit { model.run("positions.rename", ["position": .string(position.id), "name": .string(name)]) }
                    .onAppear { name = position.name }
                    .onChange(of: position.name) { _, new in name = new }
                Spacer()
                Text(position.frames.isEmpty ? "No frames" : "\(position.frames.count) frame\(position.frames.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                ShortcutRecorder(model: model, position: position)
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

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading) {
                Text(model.displays.first { $0.key == frame.display }?.label ?? frame.display).bold()
                Text(frame.size ?? "any resolution").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 130, alignment: .leading)
            field("x", $x)
            field("y", $y)
            field("w", $w)
            field("h", $h)
            Picker("", selection: Binding(
                get: { frame.effectiveArea },
                set: { save(area: $0) }
            )) {
                Text("Whole display").tag(Area.full)
                Text("Visible area").tag(Area.visible)
            }
            .frame(width: 130)
            .help("Whole display measures from the display's corner. Visible area measures from below the menu bar and beside the Dock.")
            Button { model.preview(position.id, display: frame.display) } label: { Image(systemName: "eye") }
                .help("Show where this frame is")
            Button { model.run("positions.frame.remove", ["position": .string(position.id), "index": .number(Double(index))]) } label: {
                Image(systemName: "minus.circle")
            }
            .help("Remove this frame")
        }
        .onAppear(perform: fill)
        .onChange(of: frame) { _, _ in fill() }
    }

    func field(_ label: String, _ value: Binding<String>) -> some View {
        TextField(label, text: value)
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
        input["index"] = .number(Double(index))
        model.run("positions.frame.set", input)
    }
}

func fmtNumber(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

/// Click, then press the keys. Escape cancels, Delete clears.
struct ShortcutRecorder: View {
    @ObservedObject var model: Model
    let position: Position
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        let problem = model.shortcutProblems[position.id]
        Button {
            recording ? stop() : start()
        } label: {
            HStack(spacing: 4) {
                if problem != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                Text(recording ? "Press keys…" : (position.shortcut.flatMap { try? Shortcut($0) }?.symbols ?? "Record Shortcut"))
                    .monospaced()
            }
            .frame(minWidth: 120)
        }
        .help(problem ?? "Click, then press the shortcut. Escape cancels, Delete clears.")
        .onDisappear(perform: stop)
    }

    func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 && flags.isEmpty { stop(); return nil } // Escape
            if (event.keyCode == 51 || event.keyCode == 117) && flags.isEmpty { // Delete
                model.run("positions.shortcut.clear", ["position": .string(position.id)])
                stop()
                return nil
            }
            var mods: Shortcut.Modifiers = []
            if flags.contains(.control) { mods.insert(.control) }
            if flags.contains(.option) { mods.insert(.option) }
            if flags.contains(.shift) { mods.insert(.shift) }
            if flags.contains(.command) { mods.insert(.command) }
            do {
                let s = try Shortcut(keyCode: UInt32(event.keyCode), modifiers: mods)
                model.run("positions.shortcut.set", ["position": .string(position.id), "shortcut": .string(s.description)])
            } catch let e as PerchError {
                model.lastError = e.description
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

// MARK: - Displays

struct DisplaysPane: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Perch recognizes each display by its own id and serial number, so frames follow it across docks, restarts and other Macs.")
                .foregroundStyle(.secondary)
            List(model.displays) { row in
                DisplayRowView(model: model, row: row)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

struct DisplayRowView: View {
    @ObservedObject var model: Model
    let row: DisplayRow
    @State private var key = ""

    var body: some View {
        HStack {
            Image(systemName: row.builtin == true ? "laptopcomputer" : "display")
                .foregroundStyle(row.connected ? Color.primary : Color.secondary)
            VStack(alignment: .leading) {
                Text(row.label).bold()
                Text([row.size, row.connected ? (row.main == true ? "main" : nil) : "not connected"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TextField("key, e.g. studio", text: $key)
                .frame(width: 140)
                .onSubmit(save)
                .onAppear { key = row.key ?? "" }
                .disabled(!row.connected && row.key == nil)
            if row.connected {
                Button(row.key == nil ? "Name" : "Rename", action: save)
            }
            if let k = row.key {
                Button("Forget") { model.run("displays.forget", ["display": .string(k), "force": .bool(true)]) }
                    .help("Forget this display and remove its frames from every position.")
            }
        }
    }

    func save() {
        guard let id = row.displayID, !key.isEmpty else { return }
        model.run("displays.name", ["display": .string(String(id)), "as": .string(key)])
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var model: Model
    @State private var commandMessage: String?

    var body: some View {
        Form {
            Section("Permission") {
                LabeledContent("Move windows") {
                    if model.accessibility {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Open Accessibility Settings") {
                            model.promptForAccessibility()
                            model.openAccessibilitySettings()
                        }
                    }
                }
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
            }
            Section {
                LabeledContent("Settings folder") {
                    Text(model.settingsFolder.path).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                }
                HStack {
                    Button("Choose Folder…", action: chooseFolder)
                    Button("Use This Mac Only") { model.run("sync.folder.reset") }
                }
            } header: {
                Text("Sync")
            } footer: {
                Text("Pick a folder your sync service keeps (iCloud Drive, Dropbox, Google Drive, Box). perch.json moves there, and every Mac that picks the same folder shares your positions.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Install the perch Command") { model.installCommand { commandMessage = $0 } }
                if let m = commandMessage { Text(m).textSelection(.enabled).font(.caption) }
            } header: {
                Text("Agents and the command line")
            } footer: {
                Text("Everything here is also a perch command. Agents can run `perch --llms` for the full list, `perch skills add` to install skills, or `perch mcp add` to use Perch as an MCP server.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.run("sync.folder.set", ["path": .string(url.path)])
    }
}
