import Foundation

/// The whole of paneler.json: the one file that holds your displays and positions.
/// It syncs as is, so nothing in it may describe only one Mac.
public struct PanelerConfig: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var schema: String?
    public var version: Int
    /// Your names for displays, keyed by a short key ("studio", "laptop").
    public var displays: [String: DisplayEntry]
    public var positions: [Position]
    /// Where each of your apps goes, for a set of displays.
    public var layouts: [Layout]
    /// Shortcuts for Paneler's own actions, keyed by `Action` ("next-display").
    public var shortcuts: [String: String]
    /// Drag to snap: screen edges and drop zones.
    public var zones: ZoneSettings
    /// Whether snapped windows glide to their place, and how.
    public var animation: AnimationSettings
    /// Sending Open and Save windows to a folder.
    public var folders: FolderSettings

    public init(displays: [String: DisplayEntry] = [:], positions: [Position] = [], layouts: [Layout] = [],
                shortcuts: [String: String] = [:], zones: ZoneSettings = ZoneSettings(),
                animation: AnimationSettings = AnimationSettings(), folders: FolderSettings = FolderSettings()) {
        self.schema = PanelerConfig.schemaURL
        self.version = PanelerConfig.currentVersion
        self.displays = displays
        self.positions = positions
        self.layouts = layouts
        self.shortcuts = shortcuts
        self.zones = zones
        self.animation = animation
        self.folders = folders
    }

    public static let schemaURL = "https://raw.githubusercontent.com/wkoutre/paneler/main/schema/paneler.schema.json"

    enum CodingKeys: String, CodingKey {
        case schema = "$schema", version, displays, positions, layouts, shortcuts, zones, animation, folders
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(schema, forKey: .schema)
        try c.encode(version, forKey: .version)
        try c.encode(displays, forKey: .displays)
        try c.encode(positions, forKey: .positions)
        if !layouts.isEmpty { try c.encode(layouts, forKey: .layouts) }
        if !shortcuts.isEmpty { try c.encode(shortcuts, forKey: .shortcuts) }
        if !zones.isDefault { try c.encode(zones, forKey: .zones) }
        if !animation.isDefault { try c.encode(animation, forKey: .animation) }
        if !folders.isDefault { try c.encode(folders, forKey: .folders) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(String.self, forKey: .schema)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? PanelerConfig.currentVersion
        displays = try c.decodeIfPresent([String: DisplayEntry].self, forKey: .displays) ?? [:]
        // Paneler 0.1 called positions "spots"; the next write saves them as "positions".
        let legacy = try decoder.container(keyedBy: Legacy.self)
        positions = try c.decodeIfPresent([Position].self, forKey: .positions)
            ?? legacy.decodeIfPresent([Position].self, forKey: .spots) ?? []
        layouts = try c.decodeIfPresent([Layout].self, forKey: .layouts) ?? []
        shortcuts = try c.decodeIfPresent([String: String].self, forKey: .shortcuts) ?? [:]
        zones = try c.decodeIfPresent(ZoneSettings.self, forKey: .zones) ?? ZoneSettings()
        animation = try c.decodeIfPresent(AnimationSettings.self, forKey: .animation) ?? AnimationSettings()
        folders = try c.decodeIfPresent(FolderSettings.self, forKey: .folders) ?? FolderSettings()
    }

    public func layout(_ id: String) -> Layout? { layouts.first { $0.id == id } }

    private enum Legacy: String, CodingKey { case spots }

    public func position(_ id: String) -> Position? { positions.first { $0.id == id } }
    public func positionIndex(_ id: String) -> Int? { positions.firstIndex { $0.id == id } }
}

/// Where each of your apps goes, for one set of displays: "browser on the
/// left of the studio, Messages on the right of the laptop". One shortcut puts
/// every window back; with `auto`, Paneler does it when these displays connect.
public struct Layout: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var shortcut: String?
    /// Put the windows back by itself when exactly these displays are connected.
    public var auto: Bool?
    /// The display keys connected when it was saved, sorted.
    public var screens: [String]
    public var windows: [LayoutWindow]

    public init(id: String, name: String, shortcut: String? = nil, auto: Bool? = nil, screens: [String], windows: [LayoutWindow]) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
        self.auto = auto
        self.screens = screens
        self.windows = windows
    }
}

/// One window of a layout: which app, which of its windows, and where.
public struct LayoutWindow: Codable, Equatable, Sendable {
    /// Bundle id ("com.apple.Safari").
    public var app: String
    /// The app's name when saved, for people reading the file.
    public var appName: String?
    /// The window's title when saved: matched first, so each of an app's
    /// windows goes back to its own place. Nil: the app's windows in order.
    public var title: String?
    /// Display key; x, y, w, h from its top-left corner, in points.
    public var display: String
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    /// The display's size when saved ("2560x1440"): on another resolution the
    /// window keeps the same share of the screen.
    public var size: String?
    /// The Desktop (Space) it was on, counted from 1 on its display, when
    /// macOS said.
    public var desktop: Int?

    public init(app: String, appName: String? = nil, title: String? = nil, display: String,
                x: Double, y: Double, w: Double, h: Double, size: String? = nil, desktop: Int? = nil) {
        self.size = size
        self.app = app
        self.appName = appName
        self.title = title
        self.display = display
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.desktop = desktop
    }
}

/// How Paneler recognizes one display, and what you call it.
public struct DisplayEntry: Codable, Equatable, Sendable {
    public var title: String?
    public var match: DisplayMatch
    /// The display's resolution when last seen, so a position can scale from it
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
public struct Position: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// e.g. "ctrl+opt+cmd+1". See Shortcut.
    public var shortcut: String?
    /// Always snap onto this display (a key in `displays`), wherever the window is.
    public var display: String?
    /// What to do on a display with no frame for this position.
    public var fallback: Fallback?
    /// Shown as a drop zone while you drag a window: drop it there to snap.
    public var dropZone: Bool?
    public var frames: [FrameSpec]

    public init(
        id: String, name: String, shortcut: String? = nil, display: String? = nil,
        fallback: Fallback? = nil, dropZone: Bool? = nil, frames: [FrameSpec] = []
    ) {
        self.dropZone = dropZone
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
        dropZone = try c.decodeIfPresent(Bool.self, forKey: .dropZone)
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
/// What x, y, w and h count in.
public enum FrameUnit: String, Codable, Sendable, CaseIterable {
    case points
    /// Percent of the area's width (x, w) and height (y, h).
    case percent
}

public enum Anchor: String, Codable, Sendable, CaseIterable {
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"
    /// `x` and `y` offset the window's center from the area's center.
    case center
}

/// One frame of a position: where the window goes on one display.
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
    /// points (default) or percent of the area.
    public var unit: FrameUnit?

    /// The display key that means every display: a frame for "*" is used on
    /// any display the position has no frame of its own for.
    public static let anyDisplay = "*"

    public init(
        display: String, size: String? = nil, x: Double, y: Double, w: Double, h: Double,
        area: Area? = nil, anchor: Anchor? = nil, unit: FrameUnit? = nil
    ) {
        self.unit = unit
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
        var (x, y, w, h) = (self.x, self.y, self.w, self.h)
        if unit == .percent {
            x = (x * area.w / 100).rounded(); w = (w * area.w / 100).rounded()
            y = (y * area.h / 100).rounded(); h = (h * area.h / 100).rounded()
        }
        switch effectiveAnchor {
        case .topLeft: return Rect(x: area.x + x, y: area.y + y, w: w, h: h)
        case .topRight: return Rect(x: area.maxX - x - w, y: area.y + y, w: w, h: h)
        case .bottomLeft: return Rect(x: area.x + x, y: area.maxY - y - h, w: w, h: h)
        case .bottomRight: return Rect(x: area.maxX - x - w, y: area.maxY - y - h, w: w, h: h)
        case .center: return Rect(x: area.midX - w / 2 + x, y: area.midY - h / 2 + y, w: w, h: h)
        }
    }
}
