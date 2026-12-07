import Foundation

/// The whole of perch.json: the one file that holds your displays and spots.
/// It syncs as is, so nothing in it may describe only one Mac.
public struct PerchConfig: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var schema: String?
    public var version: Int
    /// Your names for displays, keyed by a short key ("studio", "laptop").
    public var displays: [String: DisplayEntry]
    public var spots: [Spot]

    public init(displays: [String: DisplayEntry] = [:], spots: [Spot] = []) {
        self.schema = PerchConfig.schemaURL
        self.version = PerchConfig.currentVersion
        self.displays = displays
        self.spots = spots
    }

    public static let schemaURL = "https://raw.githubusercontent.com/wkoutre/perch/main/schema/perch.schema.json"

    enum CodingKeys: String, CodingKey {
        case schema = "$schema", version, displays, spots
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(String.self, forKey: .schema)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? PerchConfig.currentVersion
        displays = try c.decodeIfPresent([String: DisplayEntry].self, forKey: .displays) ?? [:]
        spots = try c.decodeIfPresent([Spot].self, forKey: .spots) ?? []
    }

    public func spot(_ id: String) -> Spot? { spots.first { $0.id == id } }
    public func spotIndex(_ id: String) -> Int? { spots.firstIndex { $0.id == id } }
}

/// How Perch recognizes one display, and what you call it.
public struct DisplayEntry: Codable, Equatable, Sendable {
    public var title: String?
    public var match: DisplayMatch
    /// The display's resolution when last seen, so a spot can scale from it
    /// while the display isn't connected.
    public var lastSize: String?

    public init(title: String? = nil, match: DisplayMatch, lastSize: String? = nil) {
        self.title = title
        self.match = match
        self.lastSize = lastSize
    }
}

/// The fingerprint of a display. Any field may be missing; see DisplayMatcher.
public struct DisplayMatch: Codable, Equatable, Sendable {
    public var uuid: String?
    public var vendor: UInt32?
    public var model: UInt32?
    public var serial: UInt32?
    public var builtin: Bool?
    /// Among connected displays of the same vendor and model, this one's place
    /// left to right (0 first). Tells identical monitors without serials apart.
    public var order: Int?

    public init(
        uuid: String? = nil, vendor: UInt32? = nil, model: UInt32? = nil, serial: UInt32? = nil,
        builtin: Bool? = nil, order: Int? = nil
    ) {
        self.uuid = uuid
        self.vendor = vendor
        self.model = model
        self.serial = serial
        self.builtin = builtin
        self.order = order
    }

    public var isEmpty: Bool {
        uuid == nil && vendor == nil && model == nil && serial == nil && builtin == nil
    }
}

/// A named place for a window, with a frame per display.
public struct Spot: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// e.g. "ctrl+opt+cmd+1". See Shortcut.
    public var shortcut: String?
    /// Always snap onto this display (a key in `displays`), wherever the window is.
    public var display: String?
    /// What to do on a display with no frame for this spot.
    public var fallback: Fallback?
    public var frames: [FrameSpec]

    public init(
        id: String, name: String, shortcut: String? = nil, display: String? = nil,
        fallback: Fallback? = nil, frames: [FrameSpec] = []
    ) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
        self.display = display
        self.fallback = fallback
        self.frames = frames
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut)
        display = try c.decodeIfPresent(String.self, forKey: .display)
        fallback = try c.decodeIfPresent(Fallback.self, forKey: .fallback)
        frames = try c.decodeIfPresent([FrameSpec].self, forKey: .frames) ?? []
    }
}

public enum Fallback: String, Codable, Sendable, CaseIterable {
    /// Do nothing and say so (the default).
    case none
    /// Scale the frame from another display proportionally.
    case scale
}

/// Which part of the display a frame is measured in.
public enum Area: String, Codable, Sendable, CaseIterable {
    /// The whole display (the default): exact, whatever the Dock and menu bar do.
    case full
    /// Below the menu bar and beside the Dock.
    case visible
}

/// Which corner `x` and `y` are measured from.
public enum Anchor: String, Codable, Sendable, CaseIterable {
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"
    /// `x` and `y` offset the window's center from the area's center.
    case center
}

/// One frame of a spot: where the window goes on one display.
public struct FrameSpec: Codable, Equatable, Sendable {
    /// A key in `displays`.
    public var display: String
    /// Only at this resolution ("2560x1440"). Nil: any resolution.
    public var size: String?
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    public var area: Area?
    public var anchor: Anchor?

    public init(
        display: String, size: String? = nil, x: Double, y: Double, w: Double, h: Double,
        area: Area? = nil, anchor: Anchor? = nil
    ) {
        self.display = display
        self.size = size
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.area = area
        self.anchor = anchor
    }

    public var effectiveArea: Area { area ?? .full }
    public var effectiveAnchor: Anchor { anchor ?? .topLeft }

    /// Same display and same resolution filter: the two describe the same slot.
    public func sameSlot(as other: FrameSpec) -> Bool {
        display == other.display && size == other.size
    }

    /// The window frame in global space, given the area it's measured in.
    public func absolute(in area: Rect) -> Rect {
        switch effectiveAnchor {
        case .topLeft: return Rect(x: area.x + x, y: area.y + y, w: w, h: h)
        case .topRight: return Rect(x: area.maxX - x - w, y: area.y + y, w: w, h: h)
        case .bottomLeft: return Rect(x: area.x + x, y: area.maxY - y - h, w: w, h: h)
        case .bottomRight: return Rect(x: area.maxX - x - w, y: area.maxY - y - h, w: w, h: h)
        case .center: return Rect(x: area.midX - w / 2 + x, y: area.midY - h / 2 + y, w: w, h: h)
        }
    }
}
