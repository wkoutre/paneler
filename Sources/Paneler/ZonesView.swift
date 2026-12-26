import AppKit
import PanelerCore
import SwiftUI

// MARK: - Drop zones

/// Drag to snap: what each screen edge does, and which positions show as
/// drop zones while you drag. Every control runs a `paneler zones` command.
struct ZonesPane: View {
    @ObservedObject var model: Model
    /// Read when the page shows and when you come back to it from System Settings.
    @State private var tiling = MacTiling.read()

    var settings: ZoneSettings { model.config.zones }
    var main: DisplayInfo? { model.screens.first { $0.main } ?? model.screens.first }

    var body: some View {
        PageHeader(title: "Drop Zones",
                   subtitle: "Drag a window by its title bar and let go at a screen edge, or over one of your drop zones, and it snaps there.")
        DSSection(nil) {
            Toggle("Snap windows you drop at an edge or on a zone", isOn: Binding(
                get: { settings.isEnabled },
                set: { model.run("zones.set", ["enabled": .bool($0)]) }))
        } footer: {
            CommandHint(command: "paneler zones set --enabled \(settings.isEnabled ? "off" : "on")")
        }
        if settings.isEnabled {
            edgesSection
            zonesSection
        }
        restoreSection
        Color.clear.frame(height: 1)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                tiling = MacTiling.read()
            }
    }

    // MARK: Screen edges

    @ViewBuilder var edgesSection: some View {
        let taken = tiling.takenEdges
        DSSection("Screen edges") {
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                if !taken.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
                        Image(systemName: Status.warn.symbol).foregroundStyle(Status.warn.color).accessibilityHidden(true)
                        Text("macOS tiles windows dropped at \(ZonesPane.phrase(taken)) itself, so Paneler leaves them to it. To use Paneler's instead, turn off “Drag windows to screen edges to tile” and “Drag windows to menu bar to fill screen” in Desktop & Dock.")
                            .foregroundStyle(DS.Palette.text).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DS.Space.space2)
                        Button("Open Desktop & Dock") { NSWorkspace.shared.open(MacTiling.settingsURL) }.fixedSize()
                    }
                    .padding(DS.Space.space3)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous).fill(Status.warn.tint))
                }
                // The screen's border, laid out as it is: corners in the corners.
                Grid(horizontalSpacing: DS.Space.space2, verticalSpacing: DS.Space.space2) {
                    GridRow { cell(.topLeft); cell(.top); cell(.topRight) }
                    GridRow {
                        cell(.left)
                        Image(systemName: "display").font(.system(size: DS.text(28), weight: .light))
                            .foregroundStyle(DS.Palette.textTertiary).frame(maxWidth: .infinity).accessibilityHidden(true)
                        cell(.right)
                    }
                    GridRow { cell(.bottomLeft); cell(.bottom); cell(.bottomRight) }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("An edge that touches another display doesn't count there, so moving a window between displays never snaps it.")
                CommandHint(command: "paneler zones edge set bottom bottom-half")
            }
        }
    }

    /// The edges macOS's tiling takes, in words.
    static func phrase(_ taken: Set<ScreenEdge>) -> String {
        if taken.count == 7 { return "the screen edges" }
        if taken == [.top] { return "the top edge" }
        return "the sides and corners"
    }

    func cell(_ edge: ScreenEdge) -> some View {
        let current = settings.target(edge)
        let leftToMacOS = tiling.takenEdges.contains(edge)
        return VStack(alignment: .leading, spacing: 4) {
            Text(edge.name).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
            DSSelect(accessibility: edge.name) {
                Button { set(edge, ZoneSettings.off) } label: { check("Off", current == nil) }
                Divider()
                Section("Ready-made") {
                    ForEach(Presets.all.flatMap(\.positions).filter { model.config.position($0.id) == nil }, id: \.id) { p in
                        Button { set(edge, p.id) } label: { check(p.name, current == p.id) }
                    }
                }
                if !model.config.positions.isEmpty {
                    Section("Your positions") {
                        ForEach(model.config.positions, id: \.id) { p in
                            Button { set(edge, p.id) } label: { check(p.name, current == p.id) }
                        }
                    }
                }
            } label: {
                Text(current.flatMap { DropZones.position($0, in: model.config)?.name } ?? "Off")
                    .font(DS.TextStyle.body)
                    .foregroundStyle(current == nil || leftToMacOS ? DS.Palette.textTertiary : DS.Palette.text)
            }
            .help(leftToMacOS ? "macOS's own tiling handles this edge now." : "Same as `paneler zones edge set \(edge.rawValue) <position>`.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder func check(_ title: String, _ on: Bool) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }

    func set(_ edge: ScreenEdge, _ position: String) {
        model.run("zones.edge.set", ["edge": .string(edge.rawValue), "position": .string(position)])
    }

    // MARK: Snapped windows

    /// Works with drag to snap off too: a shortcut can snap the window, and a drag gives its size back.
    var restoreSection: some View {
        DSSection("Snapped windows") {
            Toggle("Give a snapped window its old size back when you drag it away", isOn: Binding(
                get: { settings.restoresOnDrag },
                set: { model.run("zones.set", ["restore": .bool($0)]) }))
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("After a shortcut, an edge or a zone snaps a window, drag it by its title bar and it goes back to the size it had, staying under the pointer.")
                CommandHint(command: "paneler zones set --restore \(settings.restoresOnDrag ? "off" : "on")")
            }
        }
    }

    // MARK: Your zones

    @ViewBuilder var zonesSection: some View {
        DSSection("Your drop zones") {
            SettingRow(title: "Show them while dragging",
                       detail: settings.effectiveReveal == .always ? "On every window drag." : "Hold the key while you drag, then let go over a zone.") {
                DSPicker(accessibility: "Show drop zones",
                         selection: Binding(get: { settings.effectiveReveal },
                                            set: { model.run("zones.set", ["reveal": .string($0.rawValue)]) }),
                         options: ZoneReveal.allCases, title: \.name)
                    .frame(width: DS.scaled(170))
            }
            if model.config.positions.isEmpty {
                Text("Your positions can be drop zones. Add one on the Positions page, then turn it on here.")
                    .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                Button("Go to Positions") { model.page = .positions }
            }
            ForEach(model.config.positions, id: \.id) { p in
                HStack(spacing: DS.Space.space3) {
                    if let main {
                        FrameMap(display: main.frame,
                                 frames: Array(PositionResolver.places(of: p, config: model.config, on: main, displays: model.screens).places.prefix(1)),
                                 width: 44)
                    }
                    Toggle(p.name, isOn: Binding(
                        get: { p.dropZone == true },
                        set: { model.run($0 ? "zones.add" : "zones.remove", ["position": .string(p.id)]) }))
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("A drop zone is a position's place on the display you drag to. Where zones overlap, the smallest one under the pointer wins. Edges win over zones.")
                if let e = model.lastError { Note(text: e, isError: true) }
                CommandHint(command: "paneler zones add <position>")
            }
        }
    }
}
