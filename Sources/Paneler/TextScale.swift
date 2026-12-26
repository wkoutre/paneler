import AppKit
import Observation
import PanelerCore
import SwiftUI

/// The text size Paneler is drawn at (General › Text size, `paneler text-size`).
///
/// The design's text styles and the sizes that hold text (DesignTokens.swift)
/// are read through it, so a view that uses a token is drawn at the chosen
/// size. It is observable: SwiftUI notes each view whose body read a token and
/// draws those again when the size changes, with nothing rebuilt and no state
/// lost. Keeping a token in a `static let` would freeze it at one size.
///
/// Set by Model on the main thread, from this Mac's local.json.
@Observable
final class TextScale: @unchecked Sendable {
    static let shared = TextScale()

    private(set) var size: TextSize = .standard

    func set(_ new: TextSize) {
        if new != size { size = new }
    }
}

extension DS {
    /// A font size drawn for standard text, at the chosen text size.
    static func text(_ points: CGFloat) -> CGFloat {
        points * CGFloat(TextScale.shared.size.scale)
    }

    /// A length that holds text (a button's height, an icon beside a name, a
    /// column of words), at the chosen text size, in whole points. Spacing,
    /// corner radii and hairlines stay as they are.
    static func scaled(_ length: CGFloat) -> CGFloat {
        CGFloat(TextScale.shared.size.length(Double(length)))
    }
}

/// The sizes of Paneler's own windows and sheets at the chosen text size.
@MainActor
enum WindowSize {
    /// Drawn `width` by `height` for standard text: larger with larger text,
    /// up to what the smallest screen has room for, so a window fits whichever
    /// screen it is on. A sheet leaves `margin` for its window's place on it.
    static func fitted(_ width: CGFloat, _ height: CGFloat, margin: CGFloat = 0) -> CGSize {
        let areas = NSScreen.screens.map(\.visibleFrame.size)
        let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height
        let room = areas.isEmpty ? nil : (w: Double(areas.map(\.width).min()! - margin), h: Double(areas.map(\.height).min()! - margin - titleBar))
        let size = TextScale.shared.size.window(Double(width), Double(height), room: room)
        return CGSize(width: size.w, height: size.h)
    }

    /// Gives a window's content, below its title bar, `size`: from its top left
    /// corner, then moved to lie wholly on its screen. SwiftUI may have grown
    /// the window to its content already, so it is moved even at the right size.
    static func resize(_ window: NSWindow, content size: CGSize) {
        let old = window.frame
        let titleBar = old.height - window.contentLayoutRect.height
        // Top left coordinates, as in PanelerCore; any main height converts back.
        var frame = Coordinates.topLeft(fromCocoa: Rect(x: old.minX, y: old.minY, w: old.width, h: old.height), mainHeight: 0)
        frame.w = ceil(size.width)
        frame.h = ceil(size.height + titleBar)
        if let v = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame = frame.moved(inside: Coordinates.topLeft(fromCocoa: Rect(x: v.minX, y: v.minY, w: v.width, h: v.height), mainHeight: 0))
        }
        let c = Coordinates.cocoa(fromTopLeft: frame, mainHeight: 0)
        let new = NSRect(x: c.x, y: c.y, width: c.w, height: c.h)
        if new != old { window.setFrame(new, display: true) }
    }
}
