// Generated from Design/tokens.json by scripts/gen-tokens.py. Do not edit.
// Change the tokens there and run `make tokens`.

import AppKit
import SwiftUI

/// Paneler's design tokens. See Design/tokens.json for what each is for.
/// Text styles and sizes are at the chosen text size (TextScale.swift); the
/// numbers here are theirs at the default one.
enum DS {
    enum Palette {
        /// The window background. Pages, sheets and the capture panel sit on it.
        static let canvas = dynamic(light: 0xF5F7FA, dark: 0x0E131C)
        /// The navigation column: one step darker than canvas, so the page sits forward.
        static let sidebar = dynamic(light: 0xECEFF4, dark: 0x0A0E16)
        /// Section cards: the surface rows live on.
        static let panel = dynamic(light: 0xFFFFFF, dark: 0x151B27)
        /// Toasts, menus and anything that floats; always with border-subtle and shadow-raised.
        static let raised = dynamic(light: 0xFFFFFF, dark: 0x1B2231)
        /// Fill of a row, nav item or plain button under the pointer.
        static let hover = dynamic(light: 0xEEF3F8, dark: 0x212A3A)
        /// Fill of the open page in the navigation column. Pair with text.
        static let selected = dynamic(light: 0xE2EEF8, dark: 0x1A2D42)
        /// A display drawn to scale in FrameMap and LayoutMap: the ground places sit on.
        static let display = dynamic(light: 0xEEF2F7, dark: 0x1F2737)
        /// Hairlines between rows and around cards. Divides; never the only sign of a control.
        static let borderSubtle = dynamic(light: 0xE4E9F0, dark: 0x242E40)
        /// Outlines of text fields, selects and secondary buttons, beside a fill that marks them.
        static let border = dynamic(light: 0xCFD8E3, dark: 0x323E54)
        /// Edges that must read on their own at 3:1: key caps, a display's outline, the dashed outline of a missing place.
        static let borderStrong = dynamic(light: 0x7A859C, dark: 0x7A86A0)
        /// Titles, position and display names: what the eye lands on.
        static let text = dynamic(light: 0x141C2E, dark: 0xEEF2F8)
        /// Body copy and descriptions under a page title or in a card.
        static let textSecondary = dynamic(light: 0x434E66, dark: 0xBAC3D4)
        /// Meta: display sizes, counts, captions, commands to copy.
        static let textTertiary = dynamic(light: 0x5C6781, dark: 0x959FB6)
        /// Placeholders and disabled labels only. Below 4.5:1; never for content.
        static let textPlaceholder = dynamic(light: 0x8B95AB, dark: 0x6C7790)
        /// Paneler's sky, from the icon's title bar. The one primary button in a view, the switch tint, a place's edge in FrameMap.
        static let accent = dynamic(light: 0x0477BF, dark: 0x38BDF8)
        /// Primary button under the pointer or pressed.
        static let accentHover = dynamic(light: 0x03629E, dark: 0x67CDF9)
        /// Text and glyphs on accent and accent-hover.
        static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0B1222)
        /// Links, text buttons and the step a list is on.
        static let accentText = dynamic(light: 0x0369A1, dark: 0x7DD3FC)
        /// A place's fill in FrameMap and LayoutMap; info banners, with accent-text on it.
        static let accentTint = dynamic(light: 0xE3F2FC, dark: 0x0F2D44)
        /// Allowed, added, working: text and glyphs, always beside a word.
        static let success = dynamic(light: 0x16754A, dark: 0x4DC28A)
        /// Background of a success badge, with success on it.
        static let successTint = dynamic(light: 0xE4F5EC, dark: 0x15302A)
        /// Worth fixing, Paneler still works: text and glyphs, always beside a word.
        static let warning = dynamic(light: 0x8F5B00, dark: 0xE5B14C)
        /// Background of a warning badge or banner, with warning or text on it.
        static let warningTint = dynamic(light: 0xFBF1DC, dark: 0x33291A)
        /// Failed, refused, or a button that removes: text and glyphs, always beside a word.
        static let danger = dynamic(light: 0xBE3128, dark: 0xF38176)
        /// Background of an error banner or danger badge; a destructive button under the pointer.
        static let dangerTint = dynamic(light: 0xFCE8E6, dark: 0x3A1F21)
        /// Keyboard focus outline on every focusable control.
        static let focusRing = dynamic(light: 0x0477BF, dark: 0x67CDF9)
        /// Navigation tile behind a white symbol: Positions. The same in both themes.
        static let tileSky = dynamic(light: 0x0369A1, dark: 0x0369A1)
        /// Navigation tile: Layouts. The same in both themes.
        static let tileTeal = dynamic(light: 0x0F7C8A, dark: 0x0F7C8A)
        /// Navigation tile: Displays. The same in both themes.
        static let tileViolet = dynamic(light: 0x6F4FD8, dark: 0x6F4FD8)
        /// Navigation tile: Health. The same in both themes.
        static let tileRose = dynamic(light: 0xC8364B, dark: 0xC8364B)
        /// Navigation tile: General. The same in both themes.
        static let tileNeutral = dynamic(light: 0x6B7590, dark: 0x6B7590)
    }
    enum Space {
        /// Icon to text; between key caps.
        static let space1: CGFloat = 4
        /// Between controls in a row; a section title to its card.
        static let space2: CGFloat = 8
        /// Row padding inside a card; banner padding.
        static let space3: CGFloat = 12
        /// Card padding and the inset of a row.
        static let space4: CGFloat = 16
        /// Between sections on a page.
        static let space6: CGFloat = 24
        /// Page and sheet padding.
        static let space8: CGFloat = 32
    }
    enum Radius {
        /// Text fields, buttons, key caps, displays in FrameMap.
        static let radiusSm: CGFloat = 6
        /// Rows, banners, nav items.
        static let radiusMd: CGFloat = 10
        /// Section cards, toasts and sheets.
        static let radiusLg: CGFloat = 14
        /// Status badges and step dots.
        static let radiusPill: CGFloat = 999
    }
    enum Size {
        /// Height of every button.
        static var sizeControl: CGFloat { DS.scaled(26) }
        /// Height of the buttons that finish a sheet or step (Back, Continue, Save).
        static var sizeControlLg: CGFloat { DS.scaled(30) }
        /// Height of text fields and selects.
        static var sizeField: CGFloat { DS.scaled(28) }
        /// Height of a navigation row.
        static var sizeRow: CGFloat { DS.scaled(30) }
        /// Navigation tile: a white symbol on a coloured rounded square.
        static var sizeTile: CGFloat { DS.scaled(20) }
        /// Width of the navigation column.
        static var sizeSidebar: CGFloat { DS.scaled(216) }
    }
    enum TextStyle {
        /// A welcome step's title. Once per window.
        static var title1: Font { Font.system(size: DS.text(28), weight: .semibold, design: .default) }
        static let title1Tracking: CGFloat = -0.4
        /// Page and sheet titles.
        static var title2: Font { Font.system(size: DS.text(20), weight: .semibold, design: .default) }
        static let title2Tracking: CGFloat = -0.2
        /// Section titles above cards; a position's or layout's name.
        static var headline: Font { Font.system(size: DS.text(13), weight: .semibold, design: .default) }
        /// Everything you read: rows, descriptions, menus. The macOS standard size.
        static var body: Font { Font.system(size: DS.text(13), weight: .regular, design: .default) }
        /// The value in a sentence; button titles.
        static var bodyStrong: Font { Font.system(size: DS.text(13), weight: .medium, design: .default) }
        /// Meta under or beside a value. The smallest readable size.
        static var caption: Font { Font.system(size: DS.text(11), weight: .medium, design: .default) }
        static let captionTracking: CGFloat = 0.1
        /// Coordinates, resolutions, paths and paneler commands, so columns of numbers line up.
        static var code: Font { Font.system(size: DS.text(12), weight: .regular, design: .monospaced) }
        /// One key of a shortcut, in KeyCaps.
        static var keycap: Font { Font.system(size: DS.text(12), weight: .medium, design: .monospaced) }
    }
    enum Shadow {
        /// Section cards: barely there, so the page stays airy.
        static let shadowCard = (light: [Layer(x: 0, y: 1, blur: 2, red: 0.0784, green: 0.1098, blue: 0.1804, alpha: 0.05), Layer(x: 0, y: 6, blur: 20, red: 0.0784, green: 0.1098, blue: 0.1804, alpha: 0.05)], dark: [Layer(x: 0, y: 1, blur: 2, red: 0.0000, green: 0.0000, blue: 0.0000, alpha: 0.35)])
        /// Toasts, menus and sheets.
        static let shadowRaised = (light: [Layer(x: 0, y: 8, blur: 28, red: 0.0784, green: 0.1098, blue: 0.1804, alpha: 0.14)], dark: [Layer(x: 0, y: 8, blur: 28, red: 0.0000, green: 0.0000, blue: 0.0000, alpha: 0.5)])
        struct Layer { let x, y, blur, red, green, blue, alpha: CGFloat }
    }
}

private func dynamic(light: UInt32, dark: UInt32) -> Color {
    func ns(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light)
    })
}
