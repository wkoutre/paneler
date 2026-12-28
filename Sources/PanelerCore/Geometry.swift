import Foundation

/// A rectangle in points. Unless a doc comment says otherwise, rectangles are in
/// the global space Accessibility uses: origin at the top-left corner of the
/// main display, y growing downward.
public struct Rect: Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + w }
    public var maxY: Double { y + h }
    public var midX: Double { x + w / 2 }
    public var midY: Double { y + h / 2 }
    public var area: Double { max(0, w) * max(0, h) }

    /// The overlapping part, or nil when the two don't overlap.
    public func intersection(_ other: Rect) -> Rect? {
        let x0 = max(minX, other.minX), y0 = max(minY, other.minY)
        let x1 = min(maxX, other.maxX), y1 = min(maxY, other.maxY)
        guard x1 > x0, y1 > y0 else { return nil }
        return Rect(x: x0, y: y0, w: x1 - x0, h: y1 - y0)
    }

    /// True when every edge is within `tolerance` points of the other's.
    public func isClose(to other: Rect, tolerance: Double = 2) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
            && abs(w - other.w) <= tolerance && abs(h - other.h) <= tolerance
    }

    /// This rectangle relative to `origin`'s top-left corner.
    public func relative(to origin: Rect) -> Rect {
        Rect(x: x - origin.x, y: y - origin.y, w: w, h: h)
    }

    /// Moved, at the same size, to lie inside `area`. One larger than `area`
    /// starts at its top left corner, so a window keeps its title bar in reach.
    public func moved(inside area: Rect) -> Rect {
        Rect(x: max(area.minX, min(x, area.maxX - w)), y: max(area.minY, min(y, area.maxY - h)), w: w, h: h)
    }

    /// Rounded to whole points, which is what windows land on.
    public var rounded: Rect {
        Rect(x: x.rounded(), y: y.rounded(), w: w.rounded(), h: h.rounded())
    }

    public var description: String { "\(fmt(x)), \(fmt(y)), \(fmt(w)) × \(fmt(h))" }
}

func fmt(_ v: Double) -> String {
    wholeNumber(v) ?? String(format: abs(v) < 1e15 ? "%.1f" : "%g", v)
}

/// `v` without a decimal point; nil when it has a fraction, or is too large to
/// be a place on any screen (`Int(v)` stops the app past Int's range).
public func wholeNumber(_ v: Double) -> String? {
    abs(v) < 1e15 ? Int(exactly: v).map(String.init) : nil
}

public enum Coordinates {
    /// Converts a Cocoa (NSScreen) rectangle, whose origin is the bottom-left of
    /// the main display with y growing upward, to the global top-left space.
    /// `mainHeight` is the main display's full height in points.
    public static func topLeft(fromCocoa r: Rect, mainHeight: Double) -> Rect {
        Rect(x: r.x, y: mainHeight - (r.y + r.h), w: r.w, h: r.h)
    }

    /// The inverse of `topLeft(fromCocoa:mainHeight:)` (the conversion is its own inverse).
    public static func cocoa(fromTopLeft r: Rect, mainHeight: Double) -> Rect {
        topLeft(fromCocoa: r, mainHeight: mainHeight)
    }
}
