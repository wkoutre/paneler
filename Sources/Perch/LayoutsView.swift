import AppKit
import PerchCore
import SwiftUI

// MARK: - Layouts

/// Where each app goes for a set of displays. Saved from the windows as they
/// are; put back by a shortcut, the menu, or by itself when the displays connect.
struct LayoutsPane: View {
    @ObservedObject var model: Model
    @State private var saving = false

    var body: some View {
        PaneHeader(title: "Layouts",
                   subtitle: "A layout remembers where each of your apps goes on the displays you have now, like your browser on the left of the big display and Messages on the right of the laptop. One shortcut puts every window back.")
        HStack(spacing: DS.space2) {
            Button("Save Current Windows…") { saving = true }.buttonStyle(.perchPrimary)
                .help("Saves where every open window is now. Same as `perch layouts save`.")
        }
        if let e = model.lastError {
            Text(e).font(DS.callout).foregroundStyle(DS.fail).textSelection(.enabled)
        }
        if model.config.layouts.isEmpty {
            Card {
                Text("No layouts yet").font(DS.headline).foregroundStyle(DS.ink)
                Text("Put your windows where you like them on the displays you have connected, then save them as a layout. Give it a shortcut, and turn on Put back by itself to have Perch arrange them whenever you connect these displays again.")
                    .font(DS.body).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
                HStack { Button("Save Current Windows…") { saving = true } }
            }
        }
        ForEach(model.config.layouts, id: \.id) { layout in
            LayoutCard(model: model, layout: layout)
        }
        Card {
            HStack(spacing: DS.space2) {
                Image(systemName: "square.stack.3d.up").foregroundStyle(DS.accent)
                Text("Desktops").font(DS.headline).foregroundStyle(DS.ink)
            }
            Text("A layout saves windows from every Desktop and remembers which Desktop each was on. macOS lets Perch move only the windows on the Desktop you're looking at, so press the layout's shortcut once on each Desktop. Perch doesn't move windows from one Desktop to another: macOS doesn't allow it.")
                .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
        }
        Color.clear.frame(height: 1)
            .sheet(isPresented: $saving) { SaveLayoutSheet(model: model) { saving = false } }
    }
}

/// One layout: its displays drawn with each app's window, its shortcut, and
/// the buttons that put it back, update it or remove it.
struct LayoutCard: View {
    @ObservedObject var model: Model
    let layout: PerchCore.Layout
    @State private var name = ""
    @State private var recording = false
    @State private var message: String?

    var connectedKeys: Set<String> { Set(model.displays.filter(\.connected).compactMap(\.key)) }

    var body: some View {
        Card {
            HStack(spacing: DS.space2) {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(DS.headline)
                    .frame(maxWidth: 240)
                    .onSubmit { model.run("layouts.rename", ["layout": .string(layout.id), "name": .string(name)]) }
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
            HStack(alignment: .top, spacing: DS.space4) {
                ForEach(maps, id: \.id) { map in
                    VStack(alignment: .leading, spacing: DS.space1) {
                        LayoutMap(display: size(of: map.display), windows: map.windows.map {
                            LayoutMap.Item(frame: Rect(x: $0.x, y: $0.y, w: $0.w, h: $0.h), app: $0.appName ?? $0.app)
                        })
                        Text(label(map.display, desktop: map.desktop)).font(DS.caption)
                            .foregroundStyle(connectedKeys.contains(map.display) ? DS.muted : DS.warn)
                    }
                }
                Spacer()
            }
            Text(summary).font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            Toggle("Put back by itself when these displays connect", isOn: Binding(
                get: { layout.auto ?? false },
                set: { model.run("layouts.auto", ["layout": .string(layout.id), "on": .bool($0)]) }
            ))
            HStack(spacing: DS.space3) {
                Button("Put Back Now") { model.applyLayout(layout.id) }
                    .help("Moves every window of this layout on this Desktop to its place. Same as `perch layouts apply \(layout.id)`.")
                Button("Save Current Windows Again") { update() }
                    .help("Replaces what this layout remembers with where your windows are now.")
                Spacer()
                Button("Remove", role: .destructive) { model.run("layouts.remove", ["layout": .string(layout.id)]) }
                    .foregroundStyle(DS.fail)
            }
            if let message { Text(message).font(DS.callout).foregroundStyle(DS.ink) }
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

    func update() {
        model.run("layouts.save", ["layout": .string(layout.id)], showsErrors: false) { result in
            switch result {
            case .success(let any):
                let n = ((any as? [String: Any])?["layout"] as? [String: Any])?["windows"] as? [Any]
                message = "Saved \(n?.count ?? 0) windows."
            case .failure(let f): message = f.text
            }
        }
    }
}

/// Saves the windows as they are now, after showing which ones.
struct SaveLayoutSheet: View {
    @ObservedObject var model: Model
    let close: () -> Void
    /// Screenshots pass made-up windows, so no real window shows.
    var sample: [WindowInfo]? = nil
    @State private var name = "Desk"
    @State private var auto = true
    @State private var windows: [WindowInfo] = []
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            PaneHeader(title: "Save current windows",
                       subtitle: "Perch remembers where each of these windows is, on the displays you have now. Minimized and full-screen windows are left out.")
            TextField("Layout name, e.g. Desk", text: $name).font(DS.body).frame(maxWidth: 320)
            Card {
                if windows.isEmpty {
                    Text(model.accessibility ? "No windows to save. Open the apps you want and put them in place." : "Perch needs permission to see windows.")
                        .font(DS.body).foregroundStyle(DS.muted)
                }
                ForEach(windows.prefix(12), id: \.id) { w in
                    HStack(spacing: DS.space2) {
                        Text(w.app).font(DS.headline).foregroundStyle(DS.ink).frame(width: 140, alignment: .leading)
                        Text(w.title.isEmpty ? "Untitled" : w.title).font(DS.callout).foregroundStyle(DS.muted).lineLimit(1)
                        Spacer()
                        if let d = w.desktop { Text("Desktop \(d)").font(DS.caption).foregroundStyle(DS.muted) }
                    }
                }
                if windows.count > 12 { Text("and \(windows.count - 12) more").font(DS.callout).foregroundStyle(DS.muted) }
            }
            Toggle("Put back by itself when these displays connect", isOn: $auto)
            if let message { Text(message).font(DS.callout).foregroundStyle(DS.fail).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save Layout", action: save).buttonStyle(.perchPrimary).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || windows.isEmpty)
            }
        }
        .padding(DS.space6)
        .frame(width: 560)
        .background(DS.ground)
        .onAppear(perform: load)
    }

    func load() {
        if let sample { windows = sample } else { model.windowsToSave { windows = $0 } }
        if model.config.layouts.contains(where: { $0.name == name }) { name = "Layout \(model.config.layouts.count + 1)" }
    }

    func save() {
        model.run("layouts.save", ["layout": .string(name), "auto": .bool(auto)], showsErrors: false) { result in
            switch result {
            case .success:
                Overlays.showHUD("Saved \(name). Give it a shortcut on its card.")
                close()
            case .failure(let f): message = f.text
            }
        }
    }
}
