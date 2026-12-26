import AppKit
import PanelerCore
import SwiftUI

// Paneler's design system in SwiftUI. The tokens come from Design/tokens.json
// (DesignTokens.swift is generated from it); the components here are the
// "Paneler design system" artifact's, drawn only from those tokens. The layout
// and controls follow betterlink's design system, so the two apps read as one
// family; the colour is Paneler's own sky and slate.

extension DS {
    /// Durations and curves. Hover and focus fade in `fast`; a press in
    /// `press`; toasts slide and fade (Overlays). Nothing else animates.
    /// Views use the curves through `.motion(_:value:)`, or `still(_:_:)`
    /// inside `withAnimation`, so none of them runs under Reduce Motion
    /// (DesignRulesTests checks).
    enum Motion {
        static let fast = Animation.easeOut(duration: 0.12)
        static let press = Animation.easeOut(duration: 0.08)
        static let toggle = Animation.spring(response: 0.25, dampingFraction: 0.85)
        static let toastIn: TimeInterval = 0.22
        static let toastOut: TimeInterval = 0.35

        /// The curve, or nil (the change shows at once) under Reduce Motion.
        static func still(_ reduceMotion: Bool, _ animation: Animation) -> Animation? {
            reduceMotion ? nil : animation
        }
    }
}

extension View {
    /// `.animation(_:value:)`, except under Reduce Motion, when the change
    /// shows at once. Every state change a control animates goes through it.
    func motion<Value: Equatable>(_ animation: Animation, value: Value) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let animation: Animation
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.animation(DS.Motion.still(reduceMotion, animation), value: value)
    }
}

// MARK: - Page and section

/// A page: a scrolling column of sections on the canvas. Only the canvas
/// reaches under the window's transparent title bar; the scroll view starts
/// below it, so the page title sits level with the navigation header.
struct PageForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.space6) { content }
                .padding(.horizontal, DS.Space.space8)
                // Below the title bar, level with the navigation header.
                .padding(.top, DS.Space.space4)
                .padding(.bottom, DS.Space.space8)
                .frame(maxWidth: DS.scaled(760), alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .background(DS.Palette.canvas.ignoresSafeArea())
    }
}

/// A page's or sheet's title and the one line that says what it is for, on
/// the canvas (not in a card), like System Settings' page headers.
struct PageHeader<Accessory: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space4) {
            VStack(alignment: .leading, spacing: DS.Space.space1) {
                Text(title).font(DS.TextStyle.title2).tracking(DS.TextStyle.title2Tracking)
                    .foregroundStyle(DS.Palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text(LocalizedStringKey(subtitle)).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            accessory
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension PageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A titled card of rows separated by hairlines: panel, border-subtle,
/// radius-lg and shadow-card. The title sits above the card; an optional
/// footer (a caption) below it.
struct DSSection<Content: View, Footer: View>: View {
    let title: String?
    let content: Content
    let footer: Footer

    init(_ title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            if let title {
                Text(title)
                    .font(DS.TextStyle.headline)
                    .foregroundStyle(DS.Palette.text)
                    .accessibilityAddTraits(.isHeader)
            }
            Group(subviews: content) { rows in
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                            row
                                .padding(.horizontal, DS.Space.space4)
                                .padding(.vertical, DS.Space.space3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if i < rows.count - 1 {
                                Rectangle().fill(DS.Palette.borderSubtle).frame(height: 1)
                                    .padding(.leading, DS.Space.space4)
                            }
                        }
                    }
                    .panelCard()
                }
            }
            footer
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension DSSection where Footer == EmptyView {
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, content: content, footer: { EmptyView() })
    }
}

/// Free-form grouped content on one card (a position, a layout, a welcome
/// idea): the same surface as a DSSection's rows.
struct Card<Content: View>: View {
    var padding: CGFloat = DS.Space.space4
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space3) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelCard()
    }
}

extension View {
    /// The card surface: panel, a border-subtle edge, radius-lg, shadow-card.
    func panelCard() -> some View {
        background(RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous).fill(DS.Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous)
                .strokeBorder(DS.Palette.borderSubtle, lineWidth: 1))
            .shadowToken(DS.Shadow.shadowCard)
    }

    /// A shadow token, per appearance.
    func shadowToken(_ token: (light: [DS.Shadow.Layer], dark: [DS.Shadow.Layer])) -> some View {
        modifier(ShadowToken(token: token))
    }
}

private struct ShadowToken: ViewModifier {
    let token: (light: [DS.Shadow.Layer], dark: [DS.Shadow.Layer])
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let layers = scheme == .dark ? token.dark : token.light
        return layers.reduce(AnyView(content)) { view, l in
            AnyView(view.shadow(color: Color(.sRGB, red: l.red, green: l.green, blue: l.blue, opacity: l.alpha),
                                radius: l.blur / 2, x: l.x, y: l.y))
        }
    }
}

/// A row in a DSSection: a title with a line under it on the left, controls
/// on the right.
struct SettingRow<Trailing: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.space4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.TextStyle.body).foregroundStyle(DS.Palette.text)
                if let detail {
                    Text(detail).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DS.Space.space2)
            trailing
        }
    }
}

/// Nothing here yet: a tile, what would be here, and the buttons that add it.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let tile: Color
    let title: String
    let text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: DS.Space.space3) {
            NavTile(symbol: symbol, color: tile, size: DS.scaled(40))
            Text(title).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
            Text(text).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: DS.scaled(420))
            HStack(spacing: DS.Space.space2) { actions }
                .padding(.top, DS.Space.space1)
        }
        .padding(.vertical, DS.Space.space8)
        .padding(.horizontal, DS.Space.space6)
        .frame(maxWidth: .infinity)
        .panelCard()
    }
}

/// A white SF Symbol on a small coloured rounded square, like System
/// Settings' sidebar: every icon the same size, so the labels line up.
struct NavTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = DS.Size.sizeTile

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size / 4, style: .continuous).fill(color.gradient))
            .accessibilityHidden(true)
    }
}

/// The `paneler` command that does what a control does, to copy.
struct CommandHint: View {
    let command: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: DS.Space.space2) {
            Image(systemName: "terminal").foregroundStyle(DS.Palette.textTertiary).accessibilityHidden(true)
            Text(command)
                .font(DS.TextStyle.code)
                .foregroundStyle(DS.Palette.textTertiary)
                .lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
            Button {
                copyToPasteboard(command)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: DS.text(10), weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(copied ? DS.Palette.success : DS.Palette.textTertiary)
            .help("Copy the command")
            .accessibilityLabel(copied ? "Copied" : "Copy the command")
        }
    }
}

func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// A block of text to copy (the agent prompt): the canvas inside a card.
struct Quote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Palette.text)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(DS.Space.space3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous).fill(DS.Palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous)
                .strokeBorder(DS.Palette.borderSubtle, lineWidth: 1))
    }
}

// MARK: - Status

enum Status: String {
    case ok, warn, fail

    var color: Color { self == .ok ? DS.Palette.success : self == .warn ? DS.Palette.warning : DS.Palette.danger }
    var tint: Color { self == .ok ? DS.Palette.successTint : self == .warn ? DS.Palette.warningTint : DS.Palette.dangerTint }
    var symbol: String {
        self == .ok ? "checkmark.circle.fill" : self == .warn ? "exclamationmark.triangle.fill" : "xmark.octagon.fill"
    }
}

/// Whether one thing works: a word and a colour, never colour alone.
struct StatusBadge: View {
    let status: Status
    let label: String

    init(_ status: Status, _ label: String) {
        self.status = status
        self.label = label
    }

    var body: some View {
        HStack(spacing: DS.Space.space1) {
            Image(systemName: status.symbol).imageScale(.small)
            Text(label)
        }
        .font(DS.TextStyle.caption.weight(.semibold))
        .foregroundStyle(status.color)
        .padding(.horizontal, DS.Space.space2)
        .padding(.vertical, 3)
        .background(Capsule().fill(status.tint))
        .fixedSize()
    }
}

/// A problem that stops Paneler, with the one button that fixes it.
struct Banner: View {
    let status: Status
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
            Image(systemName: status.symbol).foregroundStyle(status.color)
            Text(text).font(DS.TextStyle.body).foregroundStyle(DS.Palette.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Space.space2)
            Button(button, action: action).buttonStyle(.dsSecondary)
        }
        .padding(DS.Space.space3)
        .background(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous).fill(status.tint))
        .transition(.opacity)
    }
}

/// A line of feedback under the control that caused it: an error in danger,
/// anything else in secondary text.
struct Note: View {
    let text: String
    var isError = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space1) {
            if isError { Image(systemName: Status.fail.symbol).imageScale(.small) }
            Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .font(DS.TextStyle.body)
        .foregroundStyle(isError ? DS.Palette.danger : DS.Palette.textSecondary)
    }
}

// MARK: - Keys

/// A shortcut as one cap per key, in macOS order.
struct KeyCaps: View {
    let shortcut: String?
    var recording = false
    var placeholder = "Record Shortcut"

    var body: some View {
        HStack(spacing: DS.Space.space1) {
            if recording {
                cap("Press keys…", sans: true)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                        .strokeBorder(DS.Palette.focusRing, lineWidth: 1.5))
            } else if let text = shortcut, let s = try? Shortcut(text) {
                ForEach(Array(KeyCaps.caps(s).enumerated()), id: \.offset) { _, c in cap(c) }
            } else {
                cap(placeholder, sans: true, dashed: true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(recording ? "Press the new shortcut" : shortcut ?? placeholder)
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
            .font(sans ? DS.TextStyle.caption : DS.TextStyle.keycap)
            .foregroundStyle(dashed ? DS.Palette.textTertiary : DS.Palette.text)
            .padding(.horizontal, 6)
            .frame(minWidth: DS.scaled(22), minHeight: DS.scaled(22))
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .fill(dashed ? Color.clear : DS.Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .strokeBorder(dashed ? DS.Palette.borderStrong : DS.Palette.border,
                              style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])))
            // A key's lower edge, as on a keyboard.
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .fill(dashed ? Color.clear : DS.Palette.border).offset(y: 1))
    }
}

// MARK: - Place pictures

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
            RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous).fill(DS.Palette.display)
            RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous).strokeBorder(DS.Palette.borderStrong.opacity(0.6))
            if frames.isEmpty {
                RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                    .strokeBorder(DS.Palette.borderStrong, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .padding(width * 0.18)
            }
            ForEach(Array(frames.enumerated()), id: \.offset) { i, f in
                let r = CGRect(x: (f.x - display.x) * scale, y: (f.y - display.y) * scale, width: f.w * scale, height: f.h * scale)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                if !r.isNull {
                    let corner = min(DS.Radius.radiusSm, r.width / 4, r.height / 4)
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(DS.Palette.accentTint)
                        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(DS.Palette.accent, lineWidth: 1.5))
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
/// It takes the width it is offered, up to `maxWidth`, and is as tall as the
/// display's shape makes it: a row of them always fits the space it has,
/// however many displays a layout has or how wide they are.
struct LayoutMap: View {
    struct Item { var frame: Rect; var app: String }
    let display: Rect
    let windows: [Item]
    var maxWidth: CGFloat = 200

    var body: some View {
        WidthFit(aspect: max(display.w, 1) / max(display.h, 1), maxWidth: maxWidth, minHeight: 40) {
            GeometryReader { geo in drawing(width: geo.size.width, height: geo.size.height) }
        }
        .accessibilityElement()
        .accessibilityLabel(windows.isEmpty ? "No windows on this display" : "Windows: " + windows.map(\.app).joined(separator: ", "))
    }

    func drawing(width: CGFloat, height: CGFloat) -> some View {
        let scale = width / max(display.w, 1)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous).fill(DS.Palette.display)
            RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous).strokeBorder(DS.Palette.borderStrong.opacity(0.6))
            ForEach(Array(windows.enumerated()), id: \.offset) { _, item in
                let r = CGRect(x: item.frame.x * scale, y: item.frame.y * scale, width: item.frame.w * scale, height: item.frame.h * scale)
                    .intersection(CGRect(x: 0, y: 0, width: width, height: height))
                if !r.isNull {
                    let corner = min(4, r.width / 4, r.height / 4)
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(DS.Palette.accentTint)
                        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(DS.Palette.accent, lineWidth: 1))
                        .overlay(alignment: .topLeading) {
                            if r.width > DS.scaled(28), r.height > DS.scaled(14) {
                                Text(item.app).font(.system(size: DS.text(9), weight: .medium)).foregroundStyle(DS.Palette.text)
                                    // The map stays its size, so a long name shrinks to fit first.
                                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 3).padding(.top, 2)
                            }
                        }
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    /// The offered width, at most `maxWidth`, and the height that keeps the
    /// display's shape. Asked for its ideal size, it is `maxWidth` wide.
    struct WidthFit: SwiftUI.Layout {
        var aspect: CGFloat
        var maxWidth: CGFloat
        var minHeight: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = max(0, min(proposal.width ?? maxWidth, maxWidth))
            return CGSize(width: width, height: max(width / aspect, minHeight))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}

/// A layout's displays side by side, each with its label under it. The row
/// is never wider than the space it is given: each display gets an equal
/// share of it, up to `maxMapWidth`, and long labels wrap. Used by the
/// layout cards in Settings and by the Save Layout panel, which must both fit
/// a layout across three displays with an ultrawide.
struct LayoutMapsRow: View {
    struct Column: Identifiable {
        var id: String
        var display: Rect
        var windows: [LayoutMap.Item]
        var label: String
        var warn = false
    }

    let columns: [Column]
    var maxMapWidth: CGFloat = 200

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.space4) {
            ForEach(columns) { c in
                VStack(alignment: .leading, spacing: DS.Space.space1) {
                    LayoutMap(display: c.display, windows: c.windows, maxWidth: maxMapWidth)
                    Text(c.label).font(DS.TextStyle.caption)
                        .foregroundStyle(c.warn ? DS.Palette.warning : DS.Palette.textTertiary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
