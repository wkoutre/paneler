import Foundation

extension Agent {
    // MARK: - Drag to snap

    public struct EdgeView: Encodable {
        var edge: String
        var name: String
        /// The position it snaps to; nil when off.
        var position: String?
        var positionName: String?
        /// Still what Paneler starts with.
        var isDefault: Bool
        /// macOS's own tiling handles this edge, so Paneler leaves it alone.
        var leftToMacOS: Bool
    }

    public struct ZoneView: Encodable {
        var position: String
        var name: String
        /// Where it is on each connected display that has a place for it.
        var displays: [OnDisplay]
        struct OnDisplay: Encodable { var display: String; var displayID: UInt32; var rect: Rect }
    }

    public struct ZonesStatus: Encodable {
        var enabled: Bool
        /// When your drop zones show while you drag: shift, option, control, command or always.
        var reveal: String
        /// Dragging a window Paneler snapped gives it back its old size.
        var restore: Bool
        var edges: [EdgeView]
        var zones: [ZoneView]
        /// macOS's own tiling; nil when only the app can tell.
        var macOSTiling: SystemTiling?
        var notes: [String]
    }

    func zonesStatus() throws -> ZonesStatus {
        let config = try store.load()
        let tiling = host.systemTiling()
        let taken = tiling?.takenEdges ?? []
        let edges = ScreenEdge.allCases.map { e -> EdgeView in
            let id = config.zones.target(e)
            return EdgeView(edge: e.rawValue, name: e.name, position: id,
                            positionName: id.flatMap { DropZones.position($0, in: config)?.name },
                            isDefault: config.zones.edges?[e.rawValue] == nil, leftToMacOS: taken.contains(e))
        }
        let displays = (try? system.displays()) ?? []
        let names = DisplayMatcher.assign(config.displays, to: displays)
        let zones = config.positions.filter { $0.dropZone == true }.map { p in
            ZoneView(position: p.id, name: p.name, displays: arrangementOrder(displays).compactMap { d in
                PositionResolver.places(of: p, config: config, on: d, displays: displays).places.first.map {
                    .init(display: names[d.id] ?? FrameSpec.anyDisplay, displayID: d.id, rect: $0)
                }
            })
        }
        var notes: [String] = []
        if !taken.isEmpty {
            notes.append("macOS's own tiling is on, so it handles the \(taken.count == 7 ? "screen edges" : taken.sorted { $0.rawValue < $1.rawValue }.map(\.rawValue).joined(separator: ", ")) instead of Paneler. "
                         + "Turn off \"Drag windows to screen edges to tile\" and \"Drag windows to menu bar to fill screen\" in System Settings › Desktop & Dock to use Paneler's.")
        }
        if zones.isEmpty {
            notes.append("No drop zones yet: mark a position with `paneler zones add <position>`.")
        }
        return ZonesStatus(enabled: config.zones.isEnabled, reveal: config.zones.effectiveReveal.rawValue,
                           restore: config.zones.restoresOnDrag, edges: edges, zones: zones, macOSTiling: tiling, notes: notes)
    }

    /// `zones.set`: `enabled` (bool), `reveal` (shift, option, control, command,
    /// always) and `restore` (bool).
    func zonesSet(_ input: Input, _ config: inout PanelerConfig) throws -> ZoneSettings {
        guard input.has("enabled") || input.has("reveal") || input.has("restore") else {
            throw PanelerError(.badInput, "Say what to change: enabled, reveal or restore.",
                             hint: "e.g. `paneler zones set --enabled off`, `--reveal option` or `--restore off`.")
        }
        if input.has("restore") {
            // On is the default, so it's left out of paneler.json.
            config.zones.restore = (try input.bool("restore") ?? true) ? nil : false
        }
        if input.has("enabled") {
            // On is the default, so it's left out of paneler.json.
            config.zones.enabled = (try input.bool("enabled") ?? true) ? nil : false
        }
        if input.has("reveal") {
            let reveal = try input.enumValue("reveal", ZoneReveal.self)
            config.zones.reveal = reveal == .shift ? nil : reveal
        }
        return config.zones
    }

    /// `zones.edge.set`: `edge`, and `position`: a position id, "off", or "default".
    func zonesEdgeSet(_ input: Input, _ config: inout PanelerConfig) throws -> EdgeView {
        let text = try input.requireString("edge")
        guard let edge = ScreenEdge(rawValue: text) else {
            throw PanelerError(.badInput, "There's no edge \"\(text)\".",
                             hint: "Use one of: \(ScreenEdge.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let ref = try input.requireString("position")
        var edges = config.zones.edges ?? [:]
        switch ref {
        case "default": edges[edge.rawValue] = nil
        case ZoneSettings.off: edges[edge.rawValue] = edge.defaultTarget == ZoneSettings.off ? nil : ZoneSettings.off
        default:
            let id: String
            if let p = try? position(ref, in: config) { id = p.id }
            else if let p = DropZones.position(ref, in: config) { id = p.id }
            else {
                throw PanelerError(.unknownPosition, "There's no position \"\(ref)\".",
                                 hint: "Use a position from `paneler positions list`, a ready-made one from `paneler positions presets list`, or off.")
            }
            edges[edge.rawValue] = id == edge.defaultTarget ? nil : id
        }
        config.zones.edges = edges.isEmpty ? nil : edges
        let id = config.zones.target(edge)
        return EdgeView(edge: edge.rawValue, name: edge.name, position: id,
                        positionName: id.flatMap { DropZones.position($0, in: config)?.name },
                        isDefault: edges[edge.rawValue] == nil, leftToMacOS: host.systemTiling()?.takenEdges.contains(edge) ?? false)
    }

    /// `zones.add` / `zones.remove`: show a position as a drop zone, or stop.
    func zonesMark(_ input: Input, _ config: inout PanelerConfig, on: Bool) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        config.positions[i].dropZone = on ? true : nil
        return PositionView(config.positions[i])
    }

    public struct ZoneAnswer: Encodable {
        /// What a window let go of there snaps to; nil when nothing.
        var hit: ZoneHit?
        var why: String?
        /// For `zones.drop`: what happened to the window.
        var moved: Moved?
    }

    func zonePoint(_ input: Input) throws -> ScreenPoint {
        ScreenPoint(x: try input.requireDouble("x"), y: try input.requireDouble("y"))
    }

    /// `zones.hit`: what a window let go of at x, y (global points, top-left
    /// of the main display) would snap to. `revealed`: as if your zones showed.
    func zonesHit(_ input: Input) throws -> ZoneAnswer {
        let config = try store.load()
        let p = try zonePoint(input)
        let displays = try system.displays()
        let revealed = try input.bool("revealed") ?? (config.zones.effectiveReveal == .always)
        let hit = DropZones.hit(at: p, config: config, displays: displays, revealed: revealed, system: host.systemTiling() ?? .off)
        return ZoneAnswer(hit: hit, why: hit == nil ? Agent.noHitReason(p, config: config, displays: displays, revealed: revealed,
                                                                        system: host.systemTiling() ?? .off) : nil)
    }

    static func noHitReason(_ p: ScreenPoint, config: PanelerConfig, displays: [DisplayInfo], revealed: Bool, system: SystemTiling) -> String {
        if !config.zones.isEnabled { return "Drag to snap is off (`paneler zones set --enabled on`)." }
        guard let d = DropZones.display(at: p, in: displays) else { return "No display is at \(fmt(p.x)), \(fmt(p.y))." }
        if let edge = DropZones.edge(at: p, on: d, among: displays) {
            if system.takenEdges.contains(edge) { return "macOS's own tiling handles the \(edge.rawValue) edge." }
            if config.zones.target(edge) == nil { return "The \(edge.rawValue) edge is off." }
            return "The \(edge.rawValue) edge's position has no place on this display."
        }
        if !revealed { return "Not at a screen edge, and drop zones only count while they show." }
        return "No drop zone is there."
    }

    /// `zones.drop`: what letting go of a dragged window at x, y does. The app
    /// runs it when you drop a window; `window` is its id. Never moves one of
    /// Paneler's own windows.
    func zonesDrop(_ input: Input) throws -> ZoneAnswer {
        var answer = try zonesHit(input)
        guard let hit = answer.hit else { return answer }
        let window = try targetWindow(input)
        if window.pid == ProcessInfo.processInfo.processIdentifier {
            throw PanelerError(.badInput, "That's one of Paneler's own windows, which Paneler never moves.")
        }
        let config = try store.load()
        let displays = try system.displays()
        let placement = Placement(position: hit.position, display: DisplayMatcher.assign(config.displays, to: displays)[hit.displayID] ?? FrameSpec.anyDisplay,
                                  displayID: hit.displayID, frameIndex: nil, scaledFrom: nil, target: hit.target,
                                  targetOnDisplay: hit.target.relative(to: displays.first { $0.id == hit.displayID }?.frame ?? hit.target))
        answer.moved = try apply(hit.target, to: window, placement: placement, dryRun: try input.bool("dryRun") ?? false)
        return answer
    }
}
