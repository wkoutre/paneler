import AppKit
import PanelerCore
import SwiftUI

/// The one window: a column of pages, like System Settings, and the open
/// page. Every change is an agent command, the same one the CLI runs.
struct SettingsView: View {
    @ObservedObject var model: Model
    let actions: AppActions

    /// The window's smallest size: larger for larger text, so a page holds as
    /// many words to a line.
    static var minSize: CGSize { WindowSize.fitted(780, 540) }
    /// The page's width at that size: everything on a page must fit in it,
    /// because a wider page would be laid out wider than the window.
    static var pageMinWidth: CGFloat { minSize.width - DS.Size.sizeSidebar - 1 }

    var body: some View {
        HStack(spacing: 0) {
            NavColumn(model: model)
                .frame(width: DS.Size.sizeSidebar)
                .background(DS.Palette.sidebar.ignoresSafeArea())
            Rectangle().fill(DS.Palette.borderSubtle).frame(width: 1).ignoresSafeArea()
            PageForm { PageContent(model: model, actions: actions) }
                // The window decides the page's width, never the page: with
                // only maxWidth, the frame took its content's width as its
                // smallest, so a page wider than the window (an expanded
                // place row, issue 14) widened the whole HStack and slid the
                // navigation column off the left edge.
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .dsDefaults()
        .frame(minWidth: Self.minSize.width, minHeight: Self.minSize.height)
        .onAppear { model.checkHealth() }
    }
}

/// The open page, under any banners.
struct PageContent: View {
    @ObservedObject var model: Model
    let actions: AppActions

    var body: some View {
        TourNewsBanner(tour: actions.tour, actions: actions)
        Banners(model: model)
        switch model.page {
        case .positions: PositionsPane(model: model, actions: actions)
        case .zones: ZonesPane(model: model)
        case .layouts: LayoutsPane(model: model)
        case .displays: DisplaysPane(model: model)
        case .hints: HintsPane(model: model)
        case .folders: FoldersPane(model: model)
        case .health: HealthPane(model: model, actions: actions)
        case .general: GeneralPane(model: model, actions: actions)
        case .agents: AgentsPane(model: model)
        case .changelog: ChangelogPane()
        }
    }
}

/// Opens every position's places, for snapshots and the fit check.
private struct PlacesExpandedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var placesExpanded: Bool {
        get { self[PlacesExpandedKey.self] }
        set { self[PlacesExpandedKey.self] = newValue }
    }
}

extension View {
    /// What every Paneler window starts from: the design system's controls and
    /// body text for anything without a style of its own.
    func dsDefaults() -> some View {
        buttonStyle(.dsSecondary)
            .toggleStyle(.ds)
            .tint(DS.Palette.accent)
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Palette.text)
    }
}

extension Page {
    /// The tile colour behind the page's symbol, System Settings style.
    var tile: Color {
        switch self {
        case .positions: DS.Palette.tileSky
        case .zones: DS.Palette.tileSky
        case .layouts: DS.Palette.tileTeal
        case .displays, .agents: DS.Palette.tileViolet
        case .hints: DS.Palette.tileNeutral
        case .folders: DS.Palette.tileTeal
        case .health: DS.Palette.tileRose
        case .general, .changelog: DS.Palette.tileNeutral
        }
    }
}

/// The navigation column: the app and whether it is ready, then the pages as
/// size-row rows with tiles.
struct NavColumn: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space4) {
            NavHeader(model: model)
            VStack(alignment: .leading, spacing: DS.Space.space1) {
                ForEach([Page.positions, .zones, .layouts, .displays, .hints, .folders]) { NavRow(model: model, page: $0) }
            }
            VStack(alignment: .leading, spacing: DS.Space.space1) {
                ForEach([Page.health, .general, .agents, .changelog]) { NavRow(model: model, page: $0) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.space3)
        // Clear the window's traffic lights.
        .padding(.top, DS.Space.space4)
        .padding(.bottom, DS.Space.space4)
    }
}

private struct NavRow: View {
    @ObservedObject var model: Model
    let page: Page
    @State private var hovering = false

    var body: some View {
        let selected = model.page == page
        Button { model.page = page } label: {
            HStack(spacing: DS.Space.space2) {
                NavTile(symbol: page.symbol, color: page.tile)
                Text(page.title)
                    .font(selected ? DS.TextStyle.bodyStrong : DS.TextStyle.body)
                    .foregroundStyle(DS.Palette.text)
                Spacer(minLength: 0)
                if page == .health, let health = model.health, health.worst != .ok {
                    Text("\(health.needsFixing)")
                        .font(DS.TextStyle.caption.weight(.semibold))
                        .foregroundStyle(health.worst.color)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(health.worst.tint))
                        .accessibilityLabel("\(health.needsFixing) to fix")
                }
            }
            .padding(.horizontal, DS.Space.space2)
            .frame(height: DS.Size.sizeRow)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm + 1, style: .continuous)
                .fill(selected ? DS.Palette.selected : hovering ? DS.Palette.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .motion(DS.Motion.fast, value: hovering)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// App icon, name, and whether Paneler can move windows.
private struct NavHeader: View {
    @ObservedObject var model: Model

    var body: some View {
        let state = headerState
        HStack(spacing: DS.Space.space3) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: DS.scaled(36), height: DS.scaled(36))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Paneler").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                HStack(spacing: DS.Space.space1) {
                    Circle().fill(state.0.color).frame(width: DS.scaled(6), height: DS.scaled(6))
                    Text(state.1)
                }
                .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.space2)
    }

    var headerState: (Status, String) {
        if !model.accessibility { return (.fail, "Can't move windows yet") }
        if model.configError != nil { return (.fail, model.settingsMissing ? "Settings missing" : "paneler.json has a problem") }
        let n = model.config.positions.count
        return (.ok, n == 0 ? "Ready" : "\(n) position\(n == 1 ? "" : "s")")
    }
}

/// What a window asks the app to do: open the capture panel, the tour, or
/// Settings on a page.
struct AppActions {
    var newPosition: () -> Void
    var addPlace: (_ position: String, _ append: Bool) -> Void
    var showTour: (_ mode: TourPlan.Mode, _ topic: String?) -> Void
    var showSettings: (_ page: Page?) -> Void
    /// The tour, for its banner and General › Tour.
    let tour: TourModel
}

/// Problems that stop Paneler: permission, a broken paneler.json, sync conflicts.
struct Banners: View {
    @ObservedObject var model: Model

    var body: some View {
        let any = !model.accessibility || model.configError != nil || !model.conflicts.isEmpty
        if any {
            VStack(spacing: DS.Space.space2) {
                if !model.accessibility {
                    Banner(status: .fail, text: "Paneler needs permission to move windows. Nothing snaps until it's allowed.",
                           button: "Open Accessibility Settings") {
                        model.promptForAccessibility()
                        model.openAccessibilitySettings()
                    }
                }
                if model.settingsMissing, let e = model.configError {
                    Banner(status: .fail,
                           text: "\(e) No shortcut works until it's back. Connect its drive or let your sync service finish, and Paneler carries on by itself. You can also choose another folder, or This Mac Only in General.",
                           button: "Choose Folder…") { model.chooseSyncFolder() }
                } else if let e = model.configError {
                    Banner(status: .fail, text: "paneler.json has a problem, and no shortcut works until it's fixed: \(e)", button: "Show File") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.settingsFolder.appendingPathComponent("paneler.json")])
                    }
                }
                if !model.conflicts.isEmpty {
                    Banner(status: .warn,
                           text: "Your sync service left a conflicting copy: \(model.conflicts.joined(separator: ", ")). Open both, keep what you want in paneler.json, and delete the copy.",
                           button: "Show Files") {
                        NSWorkspace.shared.activateFileViewerSelecting(model.conflicts.map { model.settingsFolder.appendingPathComponent($0) })
                    }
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
        VStack(alignment: .leading, spacing: DS.Space.space4) {
            PageHeader(title: "Positions",
                       subtitle: "A position is a place for a window, with a keyboard shortcut. Press the shortcut and the window you're using moves there, on whichever display it's on.")
            HStack(spacing: DS.Space.space2) {
                // With no positions the empty state carries these two.
                if !model.config.positions.isEmpty {
                    Button("New Position…", action: actions.newPosition).buttonStyle(.dsPrimary)
                    Button("Ready-Made Positions…") { showPresets = true }
                }
                Spacer(minLength: 0)
                Button("Import from BTT…") { model.importBTT { importMessage = $0 } }
                    .buttonStyle(.dsGhost)
                    .help("Turns the window actions in a BetterTouchTool preset into positions, with their shortcuts. Same as `paneler import btt`.")
            }
            if let m = importMessage { Note(text: m) }
            if let e = model.lastError { Note(text: e, isError: true) }
        }
        // None loaded isn't none made: the banner says the settings are missing.
        if model.config.positions.isEmpty, !model.settingsMissing {
            EmptyState(symbol: Page.positions.symbol, tile: Page.positions.tile, title: "No positions yet",
                       text: "Start with ready-made halves, thirds and quarters, or put a window where you want it and save that place as a position.") {
                Button("New Position…", action: actions.newPosition).buttonStyle(.dsPrimary)
                Button("Ready-Made Positions…") { showPresets = true }
            }
        }
        ForEach(model.config.positions, id: \.id) { position in
            PositionCard(model: model, position: position, actions: actions)
        }
        Color.clear.frame(height: 1)
            .sheet(isPresented: $showPresets) { PresetsSheet(model: model) { showPresets = false } }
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

/// A name that is edited where it is shown: plain until hovered or focused.
struct InlineName: View {
    let prompt: String
    @Binding var text: String
    let commit: () -> Void
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain)
            .scrollsWhileEditing()
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Palette.text)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, now in if !now { commit() } }
            .padding(.horizontal, 6)
            .frame(height: DS.Size.sizeControl)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .fill(focused ? DS.Palette.canvas : hovering ? DS.Palette.hover : .clear))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .strokeBorder(focused ? DS.Palette.focusRing : .clear, lineWidth: 1.5))
            .padding(.leading, -6)
            .onHover { hovering = $0 }
            .motion(DS.Motion.fast, value: hovering)
            .frame(maxWidth: DS.scaled(260), alignment: .leading)
            .help("Click to rename")
    }
}

/// One position: name, shortcut, and where it puts a window on each display.
struct PositionCard: View {
    @ObservedObject var model: Model
    let position: Position
    let actions: AppActions
    @Environment(\.placesExpanded) private var placesExpanded
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var name = ""

    var body: some View {
        Card {
            HStack(spacing: DS.Space.space2) {
                InlineName(prompt: "Name", text: $name) {
                    if name != position.name {
                        model.run("positions.rename", ["position": .string(position.id), "name": .string(name)]) { result in
                            if case .failure = result { name = position.name }
                        }
                    }
                }
                .onAppear { name = position.name }
                .onChange(of: position.name) { _, new in name = new }
                Spacer()
                ShortcutRecorder(model: model, position: position)
            }
            HStack(alignment: .top, spacing: DS.Space.space4) {
                ForEach(model.screens, id: \.id) { screen in
                    let shown = PositionResolver.places(of: position, config: model.config, on: screen, displays: model.screens)
                    VStack(alignment: .leading, spacing: DS.Space.space1) {
                        Button { if !shown.places.isEmpty { model.previewPlace(shown.places[0]) } } label: {
                            FrameMap(display: screen.frame, frames: shown.places)
                        }
                        .buttonStyle(.plain)
                        .help(shown.places.isEmpty ? "No place on this display yet." : "Show where it goes on this display")
                        Text(label(screen)).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        if shown.places.count > 1 {
                            Text("Press again: \(shown.places.count) places").font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        } else if shown.scaled {
                            Text("Scaled from another display").font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        }
                    }
                }
                Spacer()
            }
            Button {
                withAnimation(DS.Motion.still(reduceMotion, DS.Motion.fast)) { expanded.toggle() }
            } label: {
                HStack(spacing: DS.Space.space1) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: DS.text(9), weight: .bold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Text(expanded ? "Hide Places" : "Edit Places")
                }
            }
            .buttonStyle(.dsGhost)
            .padding(.leading, -10)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                Rectangle().fill(DS.Palette.borderSubtle).frame(height: 1)
                PositionDetails(model: model, position: position, actions: actions)
            }
        }
        .onAppear { if placesExpanded { expanded = true } }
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
        VStack(alignment: .leading, spacing: DS.Space.space3) {
            if position.frames.isEmpty {
                Text("No places yet. Add one by putting a window where this position should be.")
                    .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
            }
            ForEach(Array(position.frames.enumerated()), id: \.offset) { index, frame in
                FrameRow(model: model, position: position, index: index, frame: frame)
            }
            HStack(spacing: DS.Space.space2) {
                Button("Set From a Window…") { actions.addPlace(position.id, false) }
                    .help("Put a window where this position should be on its display, then save. Replaces the place on that display.")
                Button("Add Another Place…") { actions.addPlace(position.id, true) }
                    .help("Adds a second place on the same display. Pressing the shortcut again moves the window there.")
            }
            HStack(spacing: DS.Space.space3) {
                Text("Display").foregroundStyle(DS.Palette.textSecondary)
                DSPicker(accessibility: "Display", selection: Binding(
                    get: { position.display ?? "" },
                    set: { model.run("positions.set", ["position": .string(position.id), "display": .string($0.isEmpty ? "none" : $0)]) }
                ), options: [""] + model.displays.compactMap(\.key)) { key in
                    key.isEmpty ? "The window's own display" : "Always \(model.displays.first { $0.key == key }?.label ?? key)"
                }
                .frame(width: DS.scaled(260))
                Spacer(minLength: 0)
            }
            Toggle("On other displays, scale a place to fit", isOn: Binding(
                get: { position.fallback == .scale },
                set: { model.run("positions.set", ["position": .string(position.id), "fallback": .string($0 ? "scale" : "none")]) }
            ))
            HStack {
                CommandHint(command: "paneler positions show \(position.id)")
                Spacer()
                Button("Remove Position") { model.run("positions.remove", ["position": .string(position.id)]) }
                    .buttonStyle(.dsDestructive)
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
        // Two lines, so the row fits the page at the window's smallest width:
        // on one line the label, four fields, picker and buttons came to
        // about 630 pt in a card about 470 pt wide (issue 14).
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            HStack(spacing: DS.Space.space2) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(frame.display == FrameSpec.anyDisplay ? "Every display" : (model.displays.first { $0.key == frame.display }?.label ?? frame.display))
                        .font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                    Text([frame.size ?? "any resolution", percent ? "percent" : "points"].joined(separator: " · "))
                        .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: DS.Space.space2)
                DSIconButton(symbol: "eye", label: "Show where this place is") { model.preview(position.id, display: frame.display) }
                    .disabled(frame.display == FrameSpec.anyDisplay)
                DSIconButton(symbol: "minus", label: "Remove this place", destructive: true) {
                    model.run("positions.frame.remove", ["position": .string(position.id), "index": .number(Double(index))])
                }
            }
            HStack(spacing: DS.Space.space2) {
                field("x", $x)
                field("y", $y)
                field("w", $w)
                field("h", $h)
                DSPicker(accessibility: "Measured from", selection: Binding(get: { frame.effectiveArea }, set: { save(area: $0) }),
                         options: [Area.full, Area.visible]) { $0 == .full ? "Whole display" : "Below the menu bar" }
                    .frame(width: DS.scaled(158))
                    .help("Whole display measures from the display's corner. Below the menu bar measures from under the menu bar and beside the Dock.")
                Spacer(minLength: 0)
            }
        }
        .onAppear(perform: fill)
        .onChange(of: frame) { _, _ in fill() }
    }

    func field(_ label: String, _ value: Binding<String>) -> some View {
        DSTextField(label: label, text: value, prompt: label, monospaced: true, alignment: .trailing) {
            save(area: frame.effectiveArea)
        }
        .frame(width: DS.scaled(60))
    }

    func fill() {
        x = fmtNumber(frame.x); y = fmtNumber(frame.y); w = fmtNumber(frame.w); h = fmtNumber(frame.h)
    }

    /// Replaces this frame in place, when a number changed.
    func save(area: Area) {
        guard let nx = Double(x), let ny = Double(y), let nw = Double(w), let nh = Double(h) else {
            model.lastError = "x, y, w and h must be numbers."
            fill()
            return
        }
        if nx == frame.x, ny == frame.y, nw == frame.w, nh == frame.h, area == frame.effectiveArea { return }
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
    if abs(v) >= 1e15 { return String(format: "%g", v) }
    return wholeNumber(v) ?? String(format: "%.2f", v).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
}

/// Click, then press the keys. Escape cancels, Delete clears.
struct ShortcutRecorder: View {
    @ObservedObject var model: Model
    let position: Position
    @State private var recording = false

    var body: some View {
        let problem = model.problem(position.id, shortcut: position.shortcut)
        HStack(spacing: DS.Space.space2) {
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
    @State private var hovering = false

    var body: some View {
        Button { recording ? stop() : start() } label: {
            KeyCaps(shortcut: shortcut, recording: recording)
                .padding(3)
                .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm + 2, style: .continuous)
                    .fill(hovering && !recording ? DS.Palette.hover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .motion(DS.Motion.fast, value: hovering)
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
            } catch let e as PanelerError {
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
    /// Tall enough for all four sets without scrolling (macOS hides
    /// overlay scroll bars until you scroll, so a cut-off set looks missing).
    static var size: CGSize { WindowSize.fitted(660, 880, margin: 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space4) {
            PageHeader(title: "Ready-made positions",
                       subtitle: "Each works on every display, measured below the menu bar. Change any of them later.")
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.space3) {
                    ForEach(Presets.all, id: \.id) { set in
                        let added = set.positions.filter { model.config.position($0.id) != nil }.count
                        Card(padding: DS.Space.space3) {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(set.name).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                                    Text(set.summary).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
                                }
                                Spacer()
                                if added == set.positions.count {
                                    StatusBadge(.ok, "Added")
                                } else {
                                    Button(added == 0 ? "Add" : "Add the Rest") { add(set.id) }
                                }
                            }
                            HStack(alignment: .top, spacing: DS.Space.space4) {
                                ForEach(set.positions, id: \.id) { p in
                                    VStack(alignment: .leading, spacing: DS.Space.space1) {
                                        FrameMap(display: Rect(x: 0, y: 0, w: 160, h: 100),
                                                 frames: p.frames.prefix(1).map { $0.absolute(in: Rect(x: 0, y: 0, w: 160, h: 100)) }, width: 64)
                                        Text(p.name).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textSecondary)
                                        KeyCaps(shortcut: p.shortcut).scaleEffect(0.85, anchor: .leading)
                                    }
                                }
                            }
                        }
                    }
                }
                // Room for the cards' edges and shadows inside the scroll view.
                .padding(DS.Space.space1)
            }
            .scrollIndicators(.visible)
            .padding(.horizontal, -DS.Space.space1)
            if let message { Note(text: message) }
            HStack {
                CommandHint(command: "paneler positions presets list")
                Spacer()
                Button("Done", action: close).buttonStyle(.dsPrimaryLarge).keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Space.space8)
        .frame(width: PresetsSheet.size.width, height: PresetsSheet.size.height)
        .background(DS.Palette.canvas)
        .dsDefaults()
    }

    func add(_ id: String) {
        model.run("positions.presets.add", ["sets": .array([.string(id)])], showsErrors: false) { result in
            switch result {
            case .success(let any):
                let notes = ((any as? [String: Any])?["notes"] as? [String]) ?? []
                message = notes.isEmpty ? nil : notes.joined(separator: "\n")
            case .failure(let f):
                message = f.guiText
            }
        }
    }
}

// MARK: - Displays

struct DisplaysPane: View {
    @ObservedObject var model: Model

    var body: some View {
        PageHeader(title: "Displays",
                   subtitle: "Name a display once and its positions follow it across docks, restarts and other Macs. Paneler knows it by its id and serial number.")
        DSSection(nil) {
            ForEach(model.displays) { row in
                DisplayRowView(model: model, row: row)
            }
        } footer: {
            Text("A short name is how paneler.json and the `paneler` command refer to a display, for example `paneler snap <position> --display studio`.")
        }
        DisplayMovesCard(model: model)
    }
}

struct DisplayRowView: View {
    @ObservedObject var model: Model
    let row: DisplayRow
    @State private var key = ""

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.space3) {
            Group {
                if let screen = model.screens.first(where: { $0.id == row.displayID }) {
                    FrameMap(display: screen.frame, frames: [], width: 56)
                } else {
                    Image(systemName: row.builtin == true ? "laptopcomputer" : "display")
                        .font(.system(size: DS.text(22))).foregroundStyle(DS.Palette.textTertiary)
                }
            }
            .frame(width: 56)
            // Two lines, and the words and buttons never shrink: on one line
            // at the window's smallest width the 200 pt field squeezed the
            // name into two lines, the size to "7680x21" and the buttons to
            // "Re…" and "Fo…". Unshrinkable parts also make a row that is too
            // wide show up in the snapshots' fit.txt instead of truncating.
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                HStack(alignment: .top, spacing: DS.Space.space2) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.label).font(DS.TextStyle.bodyStrong).foregroundStyle(row.connected ? DS.Palette.text : DS.Palette.textTertiary)
                        Text([row.size, row.connected ? (row.main == true ? "main" : nil) : "not connected"].compactMap { $0 }.joined(separator: " · "))
                            .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                    }
                    .fixedSize()
                    Spacer(minLength: DS.Space.space2)
                    if let k = row.key {
                        Button("Forget") { model.run("displays.forget", ["display": .string(k), "force": .bool(true)]) }
                            .buttonStyle(.dsDestructive)
                            .fixedSize()
                            .help("Forget this display and remove its places from every position.")
                    }
                }
                HStack(spacing: DS.Space.space2) {
                    DSTextField(label: "Short name", text: $key, prompt: "Short name, e.g. studio", monospaced: true) {
                        if !key.isEmpty, key != row.key { save() }
                    }
                        .frame(maxWidth: DS.scaled(240))
                        .disabled(!row.connected && row.key == nil)
                        .onAppear { key = row.key ?? "" }
                    if row.connected {
                        Button(row.key == nil ? "Name" : "Rename", action: save)
                            .disabled(key.isEmpty || key == row.key)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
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
        PageHeader(title: "Health",
                   subtitle: "Everything that can stop a shortcut from working, and how to fix it. The same checks as `paneler doctor`.") {
            Button("Check Again") { model.checkHealth() }
        }
        if let health = model.health {
            DSSection(health.worst == .ok ? "Everything works" : "\(health.needsFixing) to look at") {
                ForEach(Array(health.checks.enumerated()), id: \.offset) { _, check in
                    HealthRow(model: model, check: check, actions: actions)
                }
            } footer: {
                CommandHint(command: "paneler doctor")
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
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space3) {
            Image(systemName: check.status.symbol).foregroundStyle(check.status.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Space.space1) {
                Text(check.title).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                Text(check.summary).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if let fix = check.fix, check.status != .ok {
                    Text(fix).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary).fixedSize(horizontal: false, vertical: true)
                }
                if check.status != .ok, fixButton != nil || check.command != nil {
                    // The command gets its own line, so it never truncates beside the button.
                    VStack(alignment: .leading, spacing: DS.Space.space2) {
                        if let fixIt = fixButton { Button(fixIt.0, action: fixIt.1) }
                        if let command = check.command { CommandHint(command: command) }
                    }
                    .padding(.top, DS.Space.space1)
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

    var body: some View {
        PageHeader(title: "General", subtitle: "Startup, text size, animation, updates and sync between Macs.")
        DSSection("Startup") {
            Toggle("Open Paneler at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("Shortcuts only work while Paneler is open. While this is on, macOS also opens Paneler again by itself if it ever quits unexpectedly.")
                CommandHint(command: "paneler login set \(model.openAtLogin ? "off" : "on")")
            }
        }
        DSSection("Appearance") {
            SettingRow(title: "Text size", detail: "How large Paneler's own words are, in its windows and over your screen.") {
                DSPicker(accessibility: "Text size",
                         selection: Binding(get: { model.textSize }, set: { model.setTextSize($0) }),
                         options: TextSize.allCases, title: \.title)
                    .frame(width: DS.scaled(170))
            }
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("Buttons, rows and icons are drawn to match. For this Mac only, so a synced settings folder doesn't change it on your other Macs.")
                CommandHint(command: "paneler text-size set --size \(model.textSize.rawValue)")
            }
        }
        AnimationSection(model: model)
        updatesSection
        DSSection("Sync between Macs") {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("Settings folder").foregroundStyle(DS.Palette.textSecondary)
                HStack(spacing: DS.Space.space2) {
                    Text(model.settingsFolder.path).font(DS.TextStyle.code).foregroundStyle(DS.Palette.text)
                        .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Choose Folder…") { model.chooseSyncFolder() }
                    Button("This Mac Only") { model.run("sync.folder.reset") }
                }
            }
        } footer: {
            Text("Pick a folder your sync service keeps (iCloud Drive, Dropbox, Google Drive, Box). paneler.json moves there, and every Mac that picks the same folder shares your positions.")
        }
        TourSection(tour: actions.tour, actions: actions)
        DSSection("Support Paneler") {
            HStack(spacing: DS.Space.space3) {
                Text(Support.text).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link("Chip In…", destination: Support.url).fixedSize()
            }
        } footer: {
            Text("`paneler support` gives the same link.").textSelection(.enabled)
        }
    }

    /// The same `updates.*` commands as `paneler updates`.
    @ViewBuilder var updatesSection: some View {
        if updater.isAvailable {
            DSSection("Updates") {
                SettingRow(title: "Paneler \(updater.state.version)",
                           detail: updater.readyVersion.map { "Paneler \($0) is ready to install." }) {
                    HStack(spacing: DS.Space.space2) {
                        Button("Check Now") { model.run("updates.check", reload: false) }
                        if let version = updater.readyVersion {
                            Button("Restart to Update to \(version)") { model.run("updates.install", reload: false) }
                                .buttonStyle(.dsPrimary)
                        }
                    }
                }
                Toggle("Check for updates every hour", isOn: Binding(
                    get: { updater.checksAutomatically },
                    set: { model.run("updates.set", ["checks": .bool($0)], reload: false) }))
                Toggle("Install updates automatically", isOn: Binding(
                    get: { updater.installsAutomatically },
                    set: { model.run("updates.set", ["install": .bool($0)], reload: false) }))
            } footer: {
                Text(updater.installsAutomatically
                     ? "Paneler downloads updates in the background and restarts into them once nobody has used the Mac for two minutes, or when it quits. Your shortcuts keep working."
                     : "Paneler asks before installing an update.")
            }
        } else {
            DSSection("Updates") {
                SettingRow(title: "Paneler \(updater.state.version)",
                           detail: "This copy doesn't update itself (a development build).") { EmptyView() }
            } footer: {
                Text("`paneler updates status` shows the same from the command line.").textSelection(.enabled)
            }
        }
    }

}
