import AppKit
import PerchCore
import SwiftUI

/// Perch's design system in SwiftUI: every token and component of the
/// "Perch design system" (tokens.json there is the source; keep the two equal).
enum DS {
    // MARK: Colour (light, dark)

    static let ground = color(0xF8FAFC, 0x0F172A)
    static let card = color(0xFFFFFF, 0x1E293B)
    static let cardRaised = color(0xF1F5F9, 0x334155)
    static let hairline = color(0xE2E8F0, 0x334155)
    static let controlBorder = color(0x64748B, 0x94A3B8)
    static let ink = color(0x0F172A, 0xF8FAFC)
    static let muted = color(0x475569, 0x94A3B8)
    static let accent = color(0x0369A1, 0x38BDF8)
    static let accentFill = color(0x0369A1, 0x38BDF8)
    static let onAccent = color(0xFFFFFF, 0x0F172A)
    static let accentTint = color(0xE0F2FE, 0x0C4A6E)
    static let ok = color(0x15803D, 0x4ADE80)
    static let okTint = color(0xDCFCE7, 0x052E16)
    static let warn = color(0xB45309, 0xFBBF24)
    static let warnTint = color(0xFEF3C7, 0x422006)
    static let fail = color(0xB91C1C, 0xF87171)
    static let failTint = color(0xFEE2E2, 0x450A0A)

    // MARK: Space and shape

    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space6: CGFloat = 24
    static let radiusSm: CGFloat = 4
    static let radiusMd: CGFloat = 6
    static let radiusLg: CGFloat = 10

    // MARK: Type

    static let paneTitle = Font.system(size: 20, weight: .bold)
    static let headline = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 13)
    static let callout = Font.system(size: 12)
    static let caption = Font.system(size: 11)
    static let coordinate = Font.system(size: 12, design: .monospaced)
    static let keycap = Font.system(size: 12, weight: .medium, design: .monospaced)

    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

// MARK: - Components

/// A pane's title and the one line that says what it is for.
struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space1) {
            Text(title).font(DS.paneTitle).foregroundStyle(DS.ink)
            Text(subtitle).font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Grouped content: `card` with a hairline edge and `radius-lg`, no shadow.
struct Card<Content: View>: View {
    var padding: CGFloat = DS.space3
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space3) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.radiusLg).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: DS.radiusLg).strokeBorder(DS.hairline))
    }
}

/// A shortcut as one cap per key, in macOS order.
struct KeyCaps: View {
    let shortcut: String?
    var recording = false
    var placeholder = "Record Shortcut"

    var body: some View {
        HStack(spacing: DS.space1) {
            if recording {
                cap("Press keys…", sans: true).overlay(RoundedRectangle(cornerRadius: DS.radiusSm).strokeBorder(DS.accent, lineWidth: 1.5))
            } else if let text = shortcut, let s = try? Shortcut(text) {
                ForEach(Array(KeyCaps.caps(s).enumerated()), id: \.offset) { _, c in cap(c) }
            } else {
                cap(placeholder, sans: true, dashed: true)
            }
        }
    }

    static func caps(_ s: Shortcut) -> [String] {
        let symbols = s.symbols
        var mods: [String] = []
        if s.modifiers.contains(.control) { mods.append("⌃") }
        if s.modifiers.contains(.option) { mods.append("⌥") }
        if s.modifiers.contains(.shift) { mods.append("⇧") }
        if s.modifiers.contains(.command) { mods.append("⌘") }
        let key = String(symbols.dropFirst(mods.joined().count))
        return mods + [key.isEmpty ? symbols : key]
    }

    func cap(_ text: String, sans: Bool = false, dashed: Bool = false) -> some View {
        Text(text)
            .font(sans ? DS.callout : DS.keycap)
            .foregroundStyle(dashed ? DS.muted : DS.ink)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(RoundedRectangle(cornerRadius: DS.radiusSm).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: DS.radiusSm)
                .strokeBorder(DS.controlBorder, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])))
    }
}

enum Status: String {
    case ok, warn, fail

    var color: Color { self == .ok ? DS.ok : self == .warn ? DS.warn : DS.fail }
    var tint: Color { self == .ok ? DS.okTint : self == .warn ? DS.warnTint : DS.failTint }
    var symbol: String {
        self == .ok ? "checkmark.circle.fill" : self == .warn ? "exclamationmark.triangle.fill" : "xmark.octagon.fill"
    }
}

/// Whether one thing works, as a pill with its symbol.
struct StatusBadge: View {
    let status: Status
    let label: String

    init(_ status: Status, _ label: String) {
        self.status = status
        self.label = label
    }

    var body: some View {
        Label(label, systemImage: status.symbol)
            .font(DS.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, DS.space2)
            .padding(.vertical, 3)
            .background(Capsule().fill(status.tint))
    }
}

/// A problem that stops Perch, with the one button that fixes it.
struct Banner: View {
    let status: Status
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DS.space2) {
            Image(systemName: status.symbol).foregroundStyle(status.color)
            Text(text).font(DS.body).foregroundStyle(DS.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.space2)
            Button(button, action: action)
        }
        .padding(.horizontal, DS.space3)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: DS.radiusMd).fill(status.tint))
    }
}

/// A display drawn to scale, with frames inside it. Rects are global points.
/// No frames: the dashed empty place from the icon.
struct FrameMap: View {
    let display: Rect
    let frames: [Rect]
    var width: CGFloat = 96

    var body: some View {
        let scale = width / max(display.w, 1)
        let height = max(display.h * scale, 24)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: DS.radiusSm).fill(DS.cardRaised)
            RoundedRectangle(cornerRadius: DS.radiusSm).strokeBorder(DS.controlBorder)
            if frames.isEmpty {
                RoundedRectangle(cornerRadius: DS.radiusMd)
                    .strokeBorder(DS.controlBorder, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .padding(width * 0.18)
            }
            ForEach(Array(frames.enumerated()), id: \.offset) { i, f in
                let r = CGRect(x: (f.x - display.x) * scale, y: (f.y - display.y) * scale, width: f.w * scale, height: f.h * scale)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                if !r.isNull {
                    RoundedRectangle(cornerRadius: min(DS.radiusMd, r.width / 4, r.height / 4))
                        .fill(DS.accentTint)
                        .overlay(RoundedRectangle(cornerRadius: min(DS.radiusMd, r.width / 4, r.height / 4)).strokeBorder(DS.accent, lineWidth: 1.5))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                        .opacity(i == 0 ? 1 : 0.45)
                }
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(frames.isEmpty ? "No place yet" : "\(frames.count) place\(frames.count == 1 ? "" : "s") on this display")
    }
}

/// A display with a layout's windows on it, each labelled with its app.
struct LayoutMap: View {
    struct Item { var frame: Rect; var app: String }
    let display: Rect
    let windows: [Item]
    var width: CGFloat = 200

    var body: some View {
        let scale = width / max(display.w, 1)
        let height = max(display.h * scale, 40)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: DS.radiusSm).fill(DS.cardRaised)
            RoundedRectangle(cornerRadius: DS.radiusSm).strokeBorder(DS.controlBorder)
            ForEach(Array(windows.enumerated()), id: \.offset) { _, item in
                let r = CGRect(x: item.frame.x * scale, y: item.frame.y * scale, width: item.frame.w * scale, height: item.frame.h * scale)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                if !r.isNull {
                    RoundedRectangle(cornerRadius: min(DS.radiusSm, r.width / 4, r.height / 4))
                        .fill(DS.accentTint)
                        .overlay(RoundedRectangle(cornerRadius: min(DS.radiusSm, r.width / 4, r.height / 4)).strokeBorder(DS.accent, lineWidth: 1))
                        .overlay(alignment: .topLeading) {
                            if r.width > 28, r.height > 14 {
                                Text(item.app).font(.system(size: 9, weight: .medium)).foregroundStyle(DS.ink)
                                    .lineLimit(1).padding(.horizontal, 3).padding(.top, 2)
                            }
                        }
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel(windows.isEmpty ? "No windows on this display" : "Windows: " + windows.map(\.app).joined(separator: ", "))
    }
}

/// The primary button of a pane: `accent-fill` with `on-accent` text.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.body.weight(.medium))
            .foregroundStyle(DS.onAccent)
            .padding(.horizontal, DS.space3)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: DS.radiusMd).fill(DS.accentFill))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var perchPrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
