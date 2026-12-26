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
        let room = areas.isEmpty ? nil : (w: Double(areas.map(\.width).min()! - margin), h: Double(areas.map(\.height).min()! - margin))
        let size = TextScale.shared.size.window(Double(width), Double(height), room: room)
        return CGSize(width: size.w, height: size.h)
    }

    /// Resizes a window from its top left corner, kept on its screen. `size` is
    /// the frame's, which a full-size content view fills.
    static func resize(_ window: NSWindow, to size: NSSize) {
        guard abs(window.frame.width - size.width) > 0.5 || abs(window.frame.height - size.height) > 0.5 else { return }
        var frame = NSRect(x: window.frame.minX, y: window.frame.maxY - size.height, width: size.width, height: size.height)
        if let area = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
            frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        }
        window.setFrame(frame, display: true)
    }
}
