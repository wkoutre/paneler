import Foundation

/// A connected display, read live from macOS at the moment it's needed.
public struct DisplayInfo: Codable, Equatable, Sendable {
    /// macOS's display id. Changes across reboots and reconnects: never stored.
    public var id: UInt32
    /// `CGDisplayCreateUUIDFromDisplayID`, stable for one monitor on one Mac.
    public var uuid: String?
    public var vendor: UInt32
    public var model: UInt32
    /// 0 when the monitor reports none.
    public var serial: UInt32
    public var builtin: Bool
    public var main: Bool
    /// The monitor's own name (NSScreen.localizedName).
    public var name: String
    /// Whole display, global top-left space, points.
    public var frame: Rect
    /// Below the menu bar and beside the Dock, global top-left space, points.
    public var visibleFrame: Rect
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var scale: Double

    public init(
        id: UInt32, uuid: String? = nil, vendor: UInt32 = 0, model: UInt32 = 0, serial: UInt32 = 0,
        builtin: Bool = false, main: Bool = false, name: String = "", frame: Rect, visibleFrame: Rect? = nil,
        pixelWidth: Int? = nil, pixelHeight: Int? = nil, scale: Double = 2
    ) {
        self.id = id
        self.uuid = uuid
        self.vendor = vendor
        self.model = model
        self.serial = serial
        self.builtin = builtin
        self.main = main
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.pixelWidth = pixelWidth ?? Int(frame.w * scale)
        self.pixelHeight = pixelHeight ?? Int(frame.h * scale)
        self.scale = scale
    }

    /// The resolution in points ("Looks like" in System Settings), e.g. "2560x1440".
    /// The name to show. Some displays (a headless Mac's virtual one, some
    /// adapters) report none; this says which one it is for now. Never
    /// stored: the id in it changes across reboots.
    public var displayName: String { !name.isEmpty ? name : builtin ? "Built-in Display" : "Display \(id)" }

    public var size: String { DisplaySize(width: Int(frame.w.rounded()), height: Int(frame.h.rounded())).description }
}

/// A resolution in points, written "2560x1440".
public struct DisplaySize: Equatable, Hashable, Sendable, CustomStringConvertible {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public init?(_ text: String) {
        let parts = text.lowercased().split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else { return nil }
        self.init(width: w, height: h)
    }

    public var description: String { "\(width)x\(height)" }
}

/// A window, as Accessibility reports it.
public struct WindowInfo: Codable, Equatable, Sendable {
    /// CGWindowID. 0 when macOS wouldn't say.
    public var id: UInt32
    public var pid: Int32
    public var app: String
    public var bundleID: String?
    public var title: String
    /// Global top-left space, points.
    public var frame: Rect
    public var fullscreen: Bool
    public var minimized: Bool
    /// The Desktop (Space) it's on, from 1 on its display; nil when macOS
    /// wouldn't say or it's on every Desktop.
    public var desktop: Int?

    public init(
        id: UInt32, pid: Int32 = 0, app: String, bundleID: String? = nil, title: String = "",
        frame: Rect, fullscreen: Bool = false, minimized: Bool = false, desktop: Int? = nil
    ) {
        self.desktop = desktop
        self.id = id
        self.pid = pid
        self.app = app
        self.bundleID = bundleID
        self.title = title
        self.frame = frame
        self.fullscreen = fullscreen
        self.minimized = minimized
    }
}

/// What PanelerCore needs from macOS. The app implements it with Accessibility
/// and CoreGraphics (PanelerSystem); tests use a fake.
public protocol WindowSystem: Sendable {
    func displays() throws -> [DisplayInfo]
    func windows(app: String?) throws -> [WindowInfo]
    func focusedWindow() throws -> WindowInfo
    func window(id: UInt32) throws -> WindowInfo
    /// Moves and resizes the window, then returns the frame it actually has.
    /// With an animation, the window glides there first (and returns once it
    /// has arrived); the system may still jump, as it does under Reduce Motion.
    func setFrame(_ frame: Rect, of window: WindowInfo, animation: SnapAnimation?) throws -> Rect
    /// Whether this process may control other apps' windows.
    func hasAccessibility() -> Bool
    /// Where the pointer is now, in global top-left points; nil where there
    /// is no pointer to read.
    func pointer() -> ScreenPoint?
    /// For a window the pointer is dragging: gives it this size at the place
    /// `origin` says. `origin` may be asked more than once (before and after
    /// the resize); the last answer is where the window ends up, so it is
    /// worked out from where the pointer is by then.
    /// Returns the frame it ends with.
    func resizeHeld(_ window: WindowInfo, w: Double, h: Double, origin: () -> ScreenPoint) throws -> Rect
}

extension WindowSystem {
    public func pointer() -> ScreenPoint? { nil }

    public func resizeHeld(_ window: WindowInfo, w: Double, h: Double, origin: () -> ScreenPoint) throws -> Rect {
        let o = origin()
        return try setFrame(Rect(x: o.x, y: o.y, w: w, h: h), of: window, animation: nil)
    }

    /// Moves and resizes the window at once.
    public func setFrame(_ frame: Rect, of window: WindowInfo) throws -> Rect {
        try setFrame(frame, of: window, animation: nil)
    }
}

/// The display a window is on: the one it overlaps most, else the nearest.
public func displayFor(window: Rect, in displays: [DisplayInfo]) -> DisplayInfo? {
    guard !displays.isEmpty else { return nil }
    let overlaps = displays.map { ($0, window.intersection($0.frame)?.area ?? 0) }
    if let best = overlaps.max(by: { $0.1 < $1.1 }), best.1 > 0 { return best.0 }
    func distance(_ d: DisplayInfo) -> Double {
        let dx = d.frame.midX - window.midX, dy = d.frame.midY - window.midY
        return dx * dx + dy * dy
    }
    return displays.min(by: { distance($0) < distance($1) })
}

/// Displays in reading order: left to right, then top to bottom.
public func arrangementOrder(_ displays: [DisplayInfo]) -> [DisplayInfo] {
    displays.sorted { a, b in
        a.frame.x != b.frame.x ? a.frame.x < b.frame.x : a.frame.y < b.frame.y
    }
}
