import Foundation

/// Drag to snap: let go of a window you're dragging at a screen edge, or over
/// one of your drop zones, and it snaps there. Screen edges work like
/// Rectangle's: left and right halves, maximize at the top, quarters in the
/// corners. Drop zones are positions you mark with `dropZone`; they show while
/// you drag with the reveal key held (Shift unless you pick another).
public struct ZoneSettings: Codable, Equatable, Sendable {
    /// Nil means on.
    public var enabled: Bool?
    /// What each screen edge snaps to: a position id, or "off". An edge not
    /// listed uses its default (`ScreenEdge.defaultTarget`).
    public var edges: [String: String]?
    /// When your drop zones show while dragging. Nil means Shift.
    public var reveal: ZoneReveal?
    /// Dragging a window Paneler snapped gives it back the size it had before.
    /// Nil means on. Works with drag to snap off too.
    public var restore: Bool?

    public init(enabled: Bool? = nil, edges: [String: String]? = nil, reveal: ZoneReveal? = nil, restore: Bool? = nil) {
        self.enabled = enabled
        self.edges = edges
        self.reveal = reveal
        self.restore = restore
    }

    public var isEnabled: Bool { enabled ?? true }
    public var effectiveReveal: ZoneReveal { reveal ?? .shift }
    public var restoresOnDrag: Bool { restore ?? true }
    /// Paneler watches window drags: to snap them, or to restore a snapped window's size.
    public var watchesDrags: Bool { isEnabled || restoresOnDrag }
    /// Nothing changed from the defaults, so paneler.json leaves the key out.
    public var isDefault: Bool { enabled == nil && (edges ?? [:]).isEmpty && reveal == nil && restore == nil }

    /// What `edge` snaps to: a position id, or nil when it's off.
    public func target(_ edge: ScreenEdge) -> String? {
        let value = edges?[edge.rawValue] ?? edge.defaultTarget
        return value == ZoneSettings.off ? nil : value
    }

    public static let off = "off"
}

/// The key you hold while dragging to see your drop zones, or always.
public enum ZoneReveal: String, Codable, Sendable, CaseIterable {
    case shift, option, control, command
    /// Show them on every window drag.
    case always

    public var name: String {
        switch self {
        case .shift: return "Hold ⇧ Shift"
        case .option: return "Hold ⌥ Option"
        case .control: return "Hold ⌃ Control"
        case .command: return "Hold ⌘ Command"
        case .always: return "Always"
        }
    }
}

/// The parts of a screen's border a window can be dropped on.
public enum ScreenEdge: String, Codable, Sendable, CaseIterable {
    case topLeft = "top-left", top, topRight = "top-right"
    case left, right
    case bottomLeft = "bottom-left", bottom, bottomRight = "bottom-right"

    public var name: String {
        switch self {
        case .topLeft: return "Top left corner"
        case .top: return "Top edge"
        case .topRight: return "Top right corner"
        case .left: return "Left edge"
        case .right: return "Right edge"
        case .bottomLeft: return "Bottom left corner"
        case .bottom: return "Bottom edge"
        case .bottomRight: return "Bottom right corner"
        }
    }

    /// Ready-made positions (`Presets`), so edges work before you add any.
    public var defaultTarget: String {
        switch self {
        case .topLeft: return "top-left"
        case .top: return "maximize"
        case .topRight: return "top-right"
        case .left: return "left-half"
        case .right: return "right-half"
        case .bottomLeft: return "bottom-left"
        case .bottom: return ZoneSettings.off
        case .bottomRight: return "bottom-right"
        }
    }

    var isCorner: Bool { [.topLeft, .topRight, .bottomLeft, .bottomRight].contains(self) }
}

/// macOS's own tiling (System Settings › Desktop & Dock › Windows). While it's
/// on, macOS tiles a window dropped on that edge too, so Paneler leaves those
/// edges to it instead of both moving the window.
public struct SystemTiling: Codable, Equatable, Sendable {
    /// "Drag windows to screen edges to tile": left, right and the corners.
    public var edges: Bool
    /// "Drag windows to menu bar to fill screen": the top edge.
    public var top: Bool

    public init(edges: Bool, top: Bool) {
        self.edges = edges
        self.top = top
    }

    public static let off = SystemTiling(edges: false, top: false)

    /// The edges macOS handles itself.
    public var takenEdges: Set<ScreenEdge> {
        var taken: Set<ScreenEdge> = []
        if edges { taken.formUnion([.left, .right, .topLeft, .topRight, .bottomLeft, .bottomRight]) }
        if top { taken.insert(.top) }
        return taken
    }
}

/// A point in the global top-left space, in points.
public struct ScreenPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// What a window dropped at a point snaps to.
public struct ZoneHit: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case edge, zone }
    public var kind: Kind
    /// The edge, for `edge` hits.
    public var edge: ScreenEdge?
    public var position: String
    public var name: String
    public var displayID: UInt32
    /// Where the window goes, global top-left points.
    public var target: Rect

    public init(kind: Kind, edge: ScreenEdge?, position: String, name: String, displayID: UInt32, target: Rect) {
        self.kind = kind
        self.edge = edge
        self.position = position
        self.name = name
        self.displayID = displayID
        self.target = target
    }
}

/// A drop zone on one display, for drawing.
public struct ShownZone: Codable, Equatable, Sendable {
    public var position: String
    public var name: String
    public var rect: Rect

    public init(position: String, name: String, rect: Rect) {
        self.position = position
        self.name = name
        self.rect = rect
    }
}

public enum DropZones {
    /// How close to a screen's border the pointer has to be, in points.
    public static let edgeMargin = 5.0
    /// How far from a corner, along either edge, still counts as the corner.
    public static let cornerSize = 40.0

    /// A position by id: yours first, else a ready-made one, so an edge can
    /// snap to "left-half" before you've added it.
    public static func position(_ id: String, in config: PanelerConfig) -> Position? {
        config.position(id) ?? Presets.all.lazy.flatMap(\.positions).first { $0.id == id }
    }

    /// The display the pointer is on.
    public static func display(at p: ScreenPoint, in displays: [DisplayInfo]) -> DisplayInfo? {
        displays.first { $0.frame.contains(p) }
    }

    /// The edge of `display` the pointer is at, if any. An edge another
    /// display touches doesn't count there: the pointer crosses it on its way
    /// to that display.
    public static func edge(at p: ScreenPoint, on display: DisplayInfo, among displays: [DisplayInfo]) -> ScreenEdge? {
        let f = display.frame
        func open(_ dx: Double, _ dy: Double) -> Bool {
            let beyond = ScreenPoint(x: p.x + dx, y: p.y + dy)
            return !displays.contains { $0.id != display.id && $0.frame.contains(beyond) }
        }
        let step = edgeMargin + 2
        let left = p.x - f.minX < edgeMargin && open(-step, 0)
        let right = f.maxX - p.x <= edgeMargin && open(step, 0)
        let top = p.y - f.minY < edgeMargin && open(0, -step)
        let bottom = f.maxY - p.y <= edgeMargin && open(0, step)
        let nearTop = p.y - f.minY < cornerSize, nearBottom = f.maxY - p.y <= cornerSize
        let nearLeft = p.x - f.minX < cornerSize, nearRight = f.maxX - p.x <= cornerSize
        if (left && nearTop) || (top && nearLeft) { return .topLeft }
        if (right && nearTop) || (top && nearRight) { return .topRight }
        if (left && nearBottom) || (bottom && nearLeft) { return .bottomLeft }
        if (right && nearBottom) || (bottom && nearRight) { return .bottomRight }
        if left { return .left }
        if right { return .right }
        if top { return .top }
        if bottom { return .bottom }
        return nil
    }

    /// Your drop zones on `display`: each marked position's first place there.
    public static func zones(on display: DisplayInfo, config: PanelerConfig, displays: [DisplayInfo]) -> [ShownZone] {
        config.positions.filter { $0.dropZone == true }.compactMap { p in
            PositionResolver.places(of: p, config: config, on: display, displays: displays).places.first
                .map { ShownZone(position: p.id, name: p.name, rect: $0) }
        }
    }

    /// What a window dropped at `p` snaps to. Edges first; then, while your
    /// zones show (`revealed`), the smallest zone under the pointer. Nil:
    /// nothing, the window stays where it's dropped.
    public static func hit(
        at p: ScreenPoint, config: PanelerConfig, displays: [DisplayInfo], revealed: Bool, system: SystemTiling = .off
    ) -> ZoneHit? {
        let settings = config.zones
        guard settings.isEnabled, let display = display(at: p, in: displays) else { return nil }
        if let edge = edge(at: p, on: display, among: displays), !system.takenEdges.contains(edge),
           let id = settings.target(edge), let position = position(id, in: config),
           let target = PositionResolver.places(of: position, config: config, on: display, displays: displays).places.first {
            return ZoneHit(kind: .edge, edge: edge, position: position.id, name: position.name, displayID: display.id, target: target)
        }
        guard revealed else { return nil }
        let under = zones(on: display, config: config, displays: displays).filter { $0.rect.contains(p) }
        guard let zone = under.min(by: { $0.rect.area < $1.rect.area }) else { return nil }
        return ZoneHit(kind: .zone, edge: nil, position: zone.position, name: zone.name, displayID: display.id, target: zone.rect)
    }
}

extension Rect {
    /// The point is inside (the right and bottom edges are outside).
    public func contains(_ p: ScreenPoint) -> Bool {
        p.x >= minX && p.x < maxX && p.y >= minY && p.y < maxY
    }
}
