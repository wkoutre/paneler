import AppKit
import PanelerCore
import SwiftUI

/// The Save Layout panel: floats over every app and takes the keyboard
/// without making Paneler the active app. macOS may refuse to activate a menu
/// bar app from a hot key (measured on macOS 26: Settings came up behind the
/// focus, so Return and Escape went to the app in front). A non-activating
/// panel can be the key window while that app stays active, so typing,
/// Return and Escape reach the panel, and closing it leaves you where you were.
@MainActor
final class SaveLayoutPanel {
    private var panel: NSPanel?

    func show(model: Model, updating: String?) {
        close()
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: SaveLayoutSheet.width, height: 400),
                             styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.title = "Save Layout"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = NSColor(DS.Palette.canvas)
        // The panel grows and shrinks with each step, keeping its top edge
        // where it is. NSHostingView's own sizing options only set the
        // panel's size once (the first step, before the windows loaded).
        let host = NSHostingView(rootView: SaveLayoutSheet(model: model, updating: updating, close: { [weak self] in self?.close() },
                                                           onSize: { [weak panel] size in SaveLayoutPanel.fit(panel, to: size) }))
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func fit(_ panel: NSPanel?, to size: CGSize) {
        guard let panel, size.height > 0, abs((panel.contentView?.frame.height ?? 0) - ceil(size.height)) > 0.5 else { return }
        let top = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        panel.setContentSize(NSSize(width: SaveLayoutSheet.width, height: ceil(size.height)))
        panel.setFrameTopLeftPoint(top)
    }

    /// Titled panels can be key; this one must be, for its fields and keys.
    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}

/// Save or Update a Layout, in the Save Layout panel: the save-layout
/// shortcut, the menu and the Layouts page open it. First it asks which layout the windows go to (one
/// you have, or a new one). Updating shows what changes before saving; a new
/// layout asks for its name, a shortcut and Put back. Return goes on, Escape
/// cancels, ⌘[ goes back.
struct SaveLayoutSheet: View {
    enum Step: Equatable {
        case choose
        case update(String)
        case new
    }

    /// Made-up windows and layouts for screenshots, so no real window shows.
    struct Sample {
        var windows: [WindowInfo]
        var layouts: [PanelerCore.Layout]
        var preview: Agent.Saved?
        var step: Step
    }

    @ObservedObject var model: Model
    /// The layout to update, skipping the question; nil asks.
    var updating: String?
    let close: () -> Void
    var sample: Sample? = nil
    /// The panel follows the sheet's height as steps change and load.
    var onSize: ((CGSize) -> Void)? = nil
    /// For the snapshot fit check: no fixed width, so a step laid out wider
    /// than the panel reports its real width instead of being centred and
    /// cut off on both sides.
    var measuring = false

    @State private var step: Step = .choose
    /// The highlighted choice: a layout id, or nil for a new layout.
    @State private var choice: String?
    @State private var windows: [WindowInfo] = []
    @State private var preview: Agent.Saved?
    @State private var loading = false
    @State private var name = ""
    @State private var shortcut: String?
    @State private var recording = false
    @State private var auto = true
    @State private var message: String?
    @State private var started = false
    /// A save is on its way: Return in the name field and the default
    /// button never save twice.
    @State private var saving = false
    @FocusState private var listFocused: Bool

    static var width: CGFloat { WindowSize.fitted(600, 400).width }

    var layouts: [PanelerCore.Layout] {
        let all = sample?.layouts ?? model.config.layouts
        // The layouts saved for the displays connected now come first: they
        // are the ones you most likely mean.
        return all.filter(isForTheseDisplays) + all.filter { !isForTheseDisplays($0) }
    }

    var connectedKeys: [String] { model.displays.filter(\.connected).compactMap(\.key).sorted() }

    func isForTheseDisplays(_ l: PanelerCore.Layout) -> Bool {
        if sample != nil { return l.id == sample?.layouts.first?.id }
        return !connectedKeys.isEmpty && l.screens == connectedKeys
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space4) {
            switch step {
            case .choose: chooseStep
            case .update(let id): updateStep(id)
            case .new: newStep
            }
        }
        .padding(DS.Space.space8)
        .frame(width: measuring ? nil : SaveLayoutSheet.width)
        .background(DS.Palette.canvas)
        .dsDefaults()
        // Its own height, whatever size the panel is at the moment.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize?($0) }
        .onAppear(perform: start)
    }

    // MARK: - Which layout

    var chooseStep: some View {
        Group {
            PageHeader(title: "Save your windows", subtitle: "\(windowSummary) Update a layout with them, or save them as a new one.")
            VStack(spacing: 0) {
                ForEach(Array(layouts.enumerated()), id: \.element.id) { i, l in
                    if i > 0 { divider }
                    row(id: l.id, symbol: "rectangle.3.group", title: l.name, detail: detail(l), shortcut: l.shortcut)
                }
                if !layouts.isEmpty { divider }
                row(id: nil, symbol: "plus", title: "New Layout", detail: "Save these windows under a new name", shortcut: nil)
            }
            .panelCard()
            .focusable()
            .focusEffectDisabled()
            .focused($listFocused)
            .onKeyPress(.upArrow) { moveChoice(-1); return .handled }
            .onKeyPress(.downArrow) { moveChoice(1); return .handled }
            .onKeyPress(.return) { goOn(); return .handled }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Layouts")
            if let message { Note(text: message, isError: true) }
            HStack(spacing: DS.Space.space2) {
                Text("↑ ↓ to choose, Return to go on, Esc to cancel").font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                Spacer()
                Button("Cancel", action: close).buttonStyle(.dsSecondaryLarge).keyboardShortcut(.cancelAction)
                Button(choice == nil ? "New Layout…" : "Review Changes…", action: goOn).buttonStyle(.dsPrimaryLarge)
                    .keyboardShortcut(.defaultAction)
                    .disabled(windows.isEmpty)
            }
        }
    }

    var divider: some View {
        Rectangle().fill(DS.Palette.borderSubtle).frame(height: 1).padding(.leading, DS.scaled(26) + 26)
    }

    func row(id: String?, symbol: String, title: String, detail: String, shortcut: String?) -> some View {
        let selected = choice == id
        return HStack(spacing: DS.Space.space3) {
            Image(systemName: symbol)
                .font(.system(size: DS.text(13), weight: .semibold))
                .foregroundStyle(selected ? DS.Palette.onAccent : DS.Palette.accentText)
                .frame(width: DS.scaled(26), height: DS.scaled(26))
                .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                    .fill(selected ? DS.Palette.accent : DS.Palette.accentTint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text).lineLimit(1)
                Text(detail).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
            }
            Spacer(minLength: DS.Space.space2)
            if let shortcut { KeyCaps(shortcut: shortcut) }
            Image(systemName: "checkmark").font(.system(size: DS.text(12), weight: .bold)).foregroundStyle(DS.Palette.accentText)
                .opacity(selected ? 1 : 0).accessibilityHidden(true)
        }
        .padding(.horizontal, DS.Space.space3)
        .padding(.vertical, DS.Space.space2)
        .background(selected ? DS.Palette.selected : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { choice = id; goOn() }
        .onTapGesture { choice = id; listFocused = true }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// "6 windows · these displays" or "4 windows · for laptop, studio"
    func detail(_ l: PanelerCore.Layout) -> String {
        let count = "\(l.windows.count) window\(l.windows.count == 1 ? "" : "s")"
        if isForTheseDisplays(l) { return "\(count) · for the displays you have now" }
        return "\(count) · for \(l.screens.map(displayLabel).joined(separator: ", "))"
    }

    func moveChoice(_ by: Int) {
        let ids: [String?] = layouts.map(\.id) + [nil]
        let i = ids.firstIndex { $0 == choice } ?? 0
        choice = ids[max(0, min(ids.count - 1, i + by))]
    }

    func goOn() {
        guard !windows.isEmpty else { return }
        message = nil
        if let choice { showUpdate(choice) } else { showNew() }
    }

    // MARK: - Update

    func updateStep(_ id: String) -> some View {
        let layoutName = layouts.first { $0.id == id }?.name ?? id
        return Group {
            PageHeader(title: "Update \(layoutName)",
                       subtitle: "Here's what saving your windows now changes. \(layoutName) keeps its name, shortcut and Put back setting.")
            if let preview {
                maps(preview.layout.windows, screens: preview.layout.screens)
                changesCard(preview.changes ?? Agent.Changes(added: [], removed: [], moved: [], unchanged: 0))
                skippedNote(preview.skipped)
            } else if loading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
            }
            if let message { Note(text: message, isError: true) }
            CommandHint(command: "paneler layouts save \(id) --update")
            HStack(spacing: DS.Space.space2) {
                if updating == nil {
                    Button("Back") { step = .choose; message = nil }.buttonStyle(.dsSecondaryLarge)
                        .keyboardShortcut("[", modifiers: .command)
                }
                Spacer()
                Button("Cancel", action: close).buttonStyle(.dsSecondaryLarge).keyboardShortcut(.cancelAction)
                Button("Update Layout") { saveUpdate(id) }.buttonStyle(.dsPrimaryLarge)
                    .keyboardShortcut(.defaultAction)
                    .disabled(preview == nil)
            }
        }
    }

    func changesCard(_ c: Agent.Changes) -> some View {
        DSSection("Changes") {
            if c.isEmpty {
                Text("Every window is where \(layoutNameForStep) already has it, so nothing changes.")
                    .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(c.added.enumerated()), id: \.offset) { _, ch in
                changeRow("plus.circle.fill", DS.Palette.success, "Added", ch, "on \(displayLabel(ch.display))")
            }
            ForEach(Array(c.moved.enumerated()), id: \.offset) { _, ch in
                changeRow("arrow.right.circle.fill", DS.Palette.accentText, "Moved", ch,
                          ch.from.map { "from \(displayLabel($0)) to \(displayLabel(ch.display))" } ?? "on \(displayLabel(ch.display))")
            }
            ForEach(Array(c.removed.enumerated()), id: \.offset) { _, ch in
                changeRow("minus.circle.fill", DS.Palette.danger, "Left out", ch, "not open now")
            }
        } footer: {
            if c.unchanged > 0 {
                Text("\(c.unchanged) other window\(c.unchanged == 1 ? " stays" : "s stay") where \(c.unchanged == 1 ? "it was" : "they were").")
            }
        }
    }

    var layoutNameForStep: String {
        if case .update(let id) = step { return layouts.first { $0.id == id }?.name ?? id }
        return ""
    }

    func changeRow(_ symbol: String, _ color: Color, _ verb: String, _ ch: Agent.Change, _ where_: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(verb).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text).frame(width: DS.scaled(64), alignment: .leading)
            Text(ch.app).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text).lineLimit(1).fixedSize()
            if let title = ch.title, title != ch.app {
                Text(title).foregroundStyle(DS.Palette.textSecondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: DS.Space.space2)
            // Wraps rather than widening the row: long display names
            // ("from Odyssey G95NC to Built-in Retina Display") must fit.
            Text(where_).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                .multilineTextAlignment(.trailing).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// The windows as they'd be saved, one picture per display. The row
    /// shares the sheet's width, however many displays the layout has.
    func maps(_ windows: [LayoutWindow], screens: [String]) -> some View {
        LayoutMapsRow(columns: screens.map { key in
            LayoutMapsRow.Column(id: key, display: size(of: key, windows), windows: windows.filter { $0.display == key }.map {
                LayoutMap.Item(frame: Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h), app: $0.appName ?? $0.app)
            }, label: displayLabel(key))
        }, maxMapWidth: screens.count > 1 ? 260 : 300)
    }

    func size(of key: String, _ windows: [LayoutWindow]) -> Rect {
        if let row = model.displays.first(where: { $0.key == key }), let s = row.size.flatMap(DisplaySize.init) {
            return Rect(x: 0, y: 0, w: Double(s.width), h: Double(s.height))
        }
        if let s = windows.first(where: { $0.display == key })?.size.flatMap(DisplaySize.init) {
            return Rect(x: 0, y: 0, w: Double(s.width), h: Double(s.height))
        }
        return Rect(x: 0, y: 0, w: 1600, h: 1000)
    }

    @ViewBuilder
    func skippedNote(_ skipped: [Agent.Skipped]) -> some View {
        if !skipped.isEmpty {
            let apps = Array(Set(skipped.map(\.app))).sorted().joined(separator: ", ")
            Note(text: "Left out because they're minimized or in full screen: \(apps).")
        }
    }

    func showUpdate(_ id: String) {
        step = .update(id)
        if let sample { preview = sample.preview; return }
        preview = nil
        loading = true
        model.saveLayout(["layout": .string(id), "update": .bool(true), "dryRun": .bool(true)]) { result in
            loading = false
            switch result {
            case .success(let saved): preview = saved
            case .failure(let f): message = f.guiText
            }
        }
    }

    func saveUpdate(_ id: String) {
        guard !saving else { return }
        saving = true
        model.saveLayout(["layout": .string(id), "update": .bool(true)]) { result in
            saving = false
            switch result {
            case .success(let saved):
                Overlays.showHUD("Updated \(saved.layout.name): \(saved.layout.windows.count) window\(saved.layout.windows.count == 1 ? "" : "s").")
                close()
            case .failure(let f): message = f.guiText
            }
        }
    }

    // MARK: - New

    var newStep: some View {
        Group {
            PageHeader(title: "Save as a new layout",
                       subtitle: "Paneler remembers where each of these windows is, on the displays you have now. Minimized and full-screen windows are left out.")
            DSSection("Layout") {
                SettingRow(title: "Name") {
                    DSTextField(label: "Layout name", text: $name, prompt: "Layout name, e.g. Desk", autofocus: true, onReturn: saveNew).frame(width: DS.scaled(260))
                }
                SettingRow(title: "Shortcut", detail: "Puts these windows back. You can add one later.") {
                    KeyRecorder(shortcut: shortcut, recording: $recording) { result in
                        switch result {
                        case .set(let s): shortcut = s
                        case .clear: shortcut = nil
                        case .invalid(let m): message = m
                        }
                    }
                }
                Toggle("Put back by itself when these displays connect", isOn: $auto)
            }
            DSSection("Windows") {
                if windows.isEmpty {
                    Text(model.accessibility ? "No windows to save. Open the apps you want and put them in place." : "Paneler needs permission to see windows.")
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                // Fewer at the largest sizes, so the buttons stay on a laptop's screen.
                let shown = TextScale.shared.size.scale > 1.2 ? 3 : 6
                ForEach(windows.prefix(shown), id: \.id) { w in
                    HStack(spacing: DS.Space.space2) {
                        Text(w.app).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text).frame(width: DS.scaled(130), alignment: .leading)
                        Text(w.title.isEmpty ? "Untitled" : w.title).foregroundStyle(DS.Palette.textSecondary).lineLimit(1)
                        Spacer()
                        if let d = w.desktop { Text("Desktop \(d)").font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary) }
                    }
                }
                if windows.count > shown { Text("and \(windows.count - shown) more").foregroundStyle(DS.Palette.textTertiary) }
            }
            if let message { Note(text: message, isError: true) }
            CommandHint(command: "paneler layouts save \"\(name)\" --new")
            HStack(spacing: DS.Space.space2) {
                if !layouts.isEmpty && updating == nil {
                    Button("Back") { step = .choose; message = nil }.buttonStyle(.dsSecondaryLarge)
                        .keyboardShortcut("[", modifiers: .command)
                }
                Spacer()
                Button("Cancel", action: close).buttonStyle(.dsSecondaryLarge).keyboardShortcut(.cancelAction)
                Button("Save Layout", action: saveNew).buttonStyle(.dsPrimaryLarge).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || windows.isEmpty)
            }
        }
    }

    func showNew() {
        step = .new
        if name.isEmpty {
            let taken = Set(layouts.map { $0.name.lowercased() })
            name = taken.contains("desk") ? "Layout \(layouts.count + 1)" : "Desk"
        }
    }

    func saveNew() {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !saving else { return }
        saving = true
        var input: [String: JSONValue] = ["layout": .string(text), "name": .string(text), "new": .bool(true), "auto": .bool(auto)]
        if let shortcut { input["shortcut"] = .string(shortcut) }
        model.saveLayout(input) { result in
            saving = false
            switch result {
            case .success(let saved):
                let n = saved.layout.windows.count
                Overlays.showHUD("Saved \(saved.layout.name): \(n) window\(n == 1 ? "" : "s").\(saved.layout.shortcut == nil ? " Give it a shortcut on its card." : "")")
                close()
            case .failure(let f): message = f.guiText
            }
        }
    }

    // MARK: - Shared

    /// "8 windows open: Chrome, Messages and 3 more."
    var windowSummary: String {
        if windows.isEmpty { return model.accessibility ? "No windows are open." : "Paneler needs permission to see windows." }
        var seen = Set<String>()
        let apps = windows.compactMap { seen.insert($0.app).inserted ? $0.app : nil }
        let shown = apps.count <= 3 ? apps.joined(separator: ", ") : apps.prefix(2).joined(separator: ", ") + " and \(apps.count - 2) more"
        return "\(windows.count) window\(windows.count == 1 ? "" : "s") open: \(shown)."
    }

    func displayLabel(_ key: String) -> String {
        model.displays.first { $0.key == key }?.label ?? key
    }

    func start() {
        guard !started else { return }
        started = true
        if let sample {
            windows = sample.windows
            choice = sample.layouts.first?.id
            switch sample.step {
            case .choose: step = .choose
            case .update(let id): choice = id; step = .update(id); preview = sample.preview
            case .new: name = "Studio"; step = .new
            }
            return
        }
        model.windowsToSave { windows = $0 }
        if let updating {
            showUpdate(updating)
        } else if layouts.isEmpty {
            showNew()
        } else {
            choice = layouts.first(where: isForTheseDisplays)?.id
            step = .choose
            listFocused = true
        }
    }
}
