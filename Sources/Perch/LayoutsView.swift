import AppKit
import PerchCore
import SwiftUI

// MARK: - Layouts

/// Where each app goes for a set of displays. Saved from the windows as they
/// are; put back by a shortcut, the menu, or by itself when the displays connect.
struct LayoutsPane: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space4) {
            PageHeader(title: "Layouts",
                       subtitle: "A layout remembers where each of your apps goes on the displays you have now, like your browser on the left of the big display and Messages on the right of the laptop. One shortcut puts every window back.")
            // With no layouts the empty state carries the button.
            if !model.config.layouts.isEmpty {
                Button("Save Current Windows…") { model.beginSavingLayout() }.buttonStyle(.dsPrimary)
                    .help("Update a layout with where your windows are now, or save them as a new one. Same as `perch layouts save`.")
            }
            if let e = model.lastError { Note(text: e, isError: true) }
        }
        if model.config.layouts.isEmpty {
            EmptyState(symbol: Page.layouts.symbol, tile: Page.layouts.tile, title: "No layouts yet",
                       text: "Put your windows where you like them on the displays you have connected, then save them as a layout. Give it a shortcut, and turn on Put back by itself to have Perch arrange them whenever you connect these displays again.") {
                Button("Save Current Windows…") { model.beginSavingLayout() }.buttonStyle(.dsPrimary)
            }
        }
        ForEach(model.config.layouts, id: \.id) { layout in
            LayoutCard(model: model, layout: layout)
        }
        DSSection("Shortcut") {
            ActionShortcutRow(model: model, action: .saveLayout)
        } footer: {
            Text("Press it wherever you are to save your windows: update a layout with them, or save them as a new one.")
        }
        DSSection("Desktops") {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.space3) {
                Image(systemName: "square.stack.3d.up").foregroundStyle(DS.Palette.accentText).accessibilityHidden(true)
                Text("A layout saves windows from every Desktop and remembers which Desktop each was on. macOS lets Perch move only the windows on the Desktop you're looking at, so press the layout's shortcut once on each Desktop. Perch doesn't move windows from one Desktop to another: macOS doesn't allow it.")
                    .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        Color.clear.frame(height: 1)
            .sheet(isPresented: $model.savingLayout, onDismiss: { model.savingLayoutEnded() }) {
                SaveLayoutSheet(model: model, updating: model.savingLayoutTarget) { model.savingLayout = false }
            }
    }
}

/// One layout: its displays drawn with each app's window, its shortcut, and
/// the buttons that put it back, update it or remove it.
struct LayoutCard: View {
    @ObservedObject var model: Model
    let layout: PerchCore.Layout
    @State private var name = ""
    @State private var recording = false

    var connectedKeys: Set<String> { Set(model.displays.filter(\.connected).compactMap(\.key)) }

    var body: some View {
        Card {
            HStack(spacing: DS.Space.space2) {
                InlineName(prompt: "Name", text: $name) {
                    if name != layout.name { model.run("layouts.rename", ["layout": .string(layout.id), "name": .string(name)]) }
                }
                .onAppear { name = layout.name }
                .onChange(of: layout.name) { _, new in name = new }
                Spacer()
                let problem = model.shortcutProblems[Model.layoutPrefix + layout.id]
                if problem != nil { StatusBadge(.warn, "Taken") }
                KeyRecorder(shortcut: layout.shortcut, recording: $recording) { result in
                    switch result {
                    case .set(let s): model.run("layouts.shortcut.set", ["layout": .string(layout.id), "shortcut": .string(s)])
                    case .clear: model.run("layouts.shortcut.clear", ["layout": .string(layout.id)])
                    case .invalid(let m): model.lastError = m
                    }
                }
                .help(problem ?? "Click, then press the shortcut that puts these windows back. Escape cancels, Delete clears.")
            }
            HStack(alignment: .top, spacing: DS.Space.space4) {
                ForEach(maps, id: \.id) { map in
                    VStack(alignment: .leading, spacing: DS.Space.space1) {
                        LayoutMap(display: size(of: map.display), windows: map.windows.map {
                            LayoutMap.Item(frame: Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h), app: $0.appName ?? $0.app)
                        })
                        Text(label(map.display, desktop: map.desktop)).font(DS.TextStyle.caption)
                            .foregroundStyle(connectedKeys.contains(map.display) ? DS.Palette.textTertiary : DS.Palette.warning)
                    }
                }
                Spacer()
            }
            Text(summary).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Put back by itself when these displays connect", isOn: Binding(
                get: { layout.auto ?? false },
                set: { model.run("layouts.auto", ["layout": .string(layout.id), "on": .bool($0)]) }
            ))
            Rectangle().fill(DS.Palette.borderSubtle).frame(height: 1)
            HStack(spacing: DS.Space.space2) {
                Button("Put Back Now") { model.applyLayout(layout.id) }.buttonStyle(.dsPrimary)
                    .help("Moves every window of this layout on this Desktop to its place. Same as `perch layouts apply \(layout.id)`.")
                Button("Update…") { model.beginSavingLayout(updating: layout.id) }
                    .help("Shows what changes, then replaces what this layout remembers with where your windows are now. Same as `perch layouts save \(layout.id) --update`.")
                Spacer()
                Button("Remove") { model.run("layouts.remove", ["layout": .string(layout.id)]) }
                    .buttonStyle(.dsDestructive)
            }
        }
    }

    /// "Chrome, Messages and 3 more · 2 on Desktop 2"
    var summary: String {
        var seen = Set<String>()
        let apps = layout.windows.compactMap { w -> String? in
            let n = w.appName ?? w.app
            return seen.insert(n).inserted ? n : nil
        }
        let shown = apps.count <= 4 ? apps.joined(separator: ", ") : apps.prefix(3).joined(separator: ", ") + " and \(apps.count - 3) more"
        let desktops = Set(layout.windows.compactMap { $0.desktop })
        let onDesktops = desktops.count > 1 ? " · on Desktops \(desktops.sorted().map(String.init).joined(separator: ", "))" : ""
        let missing = layout.screens.filter { !connectedKeys.contains($0) }
        let notHere = missing.isEmpty ? "" : " · \(missing.joined(separator: ", ")) not connected"
        return "\(layout.windows.count) window\(layout.windows.count == 1 ? "" : "s"): \(shown)\(onDesktops)\(notHere)"
    }

    func size(of key: String) -> Rect {
        if let row = model.displays.first(where: { $0.key == key }), let s = row.size.flatMap(DisplaySize.init) {
            return Rect(x: 0, y: 0, w: Double(s.width), h: Double(s.height))
        }
        if let s = layout.windows.first(where: { $0.display == key })?.size.flatMap(DisplaySize.init) {
            return Rect(x: 0, y: 0, w: Double(s.width), h: Double(s.height))
        }
        return Rect(x: 0, y: 0, w: 1600, h: 1000)
    }

    /// One picture per display, and per Desktop when the layout spans
    /// several, so windows on different Desktops never look stacked.
    struct Map { var id: String; var display: String; var desktop: Int?; var windows: [LayoutWindow] }

    var maps: [Map] {
        let spans = Set(layout.windows.compactMap { $0.desktop }).count > 1
        var out: [Map] = []
        for key in layout.screens {
            let windows = layout.windows.filter { $0.display == key }
            if !spans {
                out.append(Map(id: key, display: key, desktop: nil, windows: windows))
                continue
            }
            let desktops = Array(Set(windows.map { $0.desktop ?? 0 })).sorted()
            for d in desktops {
                out.append(Map(id: "\(key)-\(d)", display: key, desktop: d == 0 ? nil : d,
                               windows: windows.filter { ($0.desktop ?? 0) == d }))
            }
            if desktops.isEmpty { out.append(Map(id: key, display: key, desktop: nil, windows: [])) }
        }
        return out
    }

    func label(_ key: String, desktop: Int?) -> String {
        let row = model.displays.first { $0.key == key }
        var parts = [row?.label ?? key]
        if let desktop { parts.append("Desktop \(desktop)") }
        if !connectedKeys.contains(key) { parts.append("not connected") }
        return parts.joined(separator: " · ")
    }
}
