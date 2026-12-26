import AppKit
import SwiftUI

// Paneler's controls, drawn from the design system (Design/tokens.json) rather
// than the system's, the same way betterlink draws its own: Button,
// TextField, Select, Toggle. Every state (rest, hover, pressed, focused,
// disabled) comes from tokens.

// MARK: Button

struct DSButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, destructive }
    enum Size { case regular, large }
    var kind: Kind = .secondary
    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        DSButtonBody(configuration: configuration, kind: kind, size: size)
    }
}

private struct DSButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DSButtonStyle.Kind
    let size: DSButtonStyle.Size
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(DS.TextStyle.bodyStrong)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, size == .large ? 14 : 10)
            .frame(height: size == .large ? DS.Size.sizeControlLg : DS.Size.sizeControl)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm + 1, style: .continuous).fill(fill(pressed: pressed)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusSm + 1, style: .continuous)
                .strokeBorder(kind == .secondary ? DS.Palette.border : .clear, lineWidth: 1))
            .shadow(color: kind == .primary && enabled ? DS.Palette.accent.opacity(0.25) : .clear, radius: 3, y: 1)
            .scaleEffect(pressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled || kind == .primary ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .motion(DS.Motion.fast, value: hovering)
            .motion(DS.Motion.press, value: pressed)
    }

    private var foreground: Color {
        switch kind {
        // A disabled primary turns into a quiet grey button: accent dimmed by
        // opacity put its label at about 2:1 on the dark canvas.
        case .primary: enabled ? DS.Palette.onAccent : DS.Palette.textTertiary
        case .secondary: DS.Palette.text
        case .ghost: DS.Palette.accentText
        case .destructive: DS.Palette.danger
        }
    }

    private func fill(pressed: Bool) -> Color {
        let active = enabled && (hovering || pressed)
        switch kind {
        case .primary: return !enabled ? DS.Palette.hover : active ? DS.Palette.accentHover : DS.Palette.accent
        case .secondary: return active ? DS.Palette.hover : DS.Palette.panel
        case .ghost: return active ? DS.Palette.accentTint : .clear
        case .destructive: return active ? DS.Palette.dangerTint : .clear
        }
    }
}

extension ButtonStyle where Self == DSButtonStyle {
    static var dsPrimary: DSButtonStyle { DSButtonStyle(kind: .primary) }
    static var dsSecondary: DSButtonStyle { DSButtonStyle(kind: .secondary) }
    static var dsGhost: DSButtonStyle { DSButtonStyle(kind: .ghost) }
    static var dsDestructive: DSButtonStyle { DSButtonStyle(kind: .destructive) }
    static var dsPrimaryLarge: DSButtonStyle { DSButtonStyle(kind: .primary, size: .large) }
    static var dsSecondaryLarge: DSButtonStyle { DSButtonStyle(kind: .secondary, size: .large) }
}

/// A round icon-only button (remove a place, preview it): quiet until hovered.
struct DSIconButton: View {
    let symbol: String
    let label: String
    /// Red on hover, for a button that removes something.
    var destructive = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: DS.text(11), weight: .semibold))
                .foregroundStyle(hovering && enabled ? (destructive ? DS.Palette.danger : DS.Palette.accentText) : DS.Palette.textTertiary)
                .frame(width: DS.scaled(24), height: DS.scaled(24))
                .background(Circle().fill(hovering && enabled ? (destructive ? DS.Palette.dangerTint : DS.Palette.accentTint) : DS.Palette.hover))
                .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .motion(DS.Motion.fast, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: Field chrome (shared by TextField and Select)

struct FieldChrome: ViewModifier {
    var focused: Bool
    var invalid: Bool = false
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 9)
            .frame(height: DS.Size.sizeField)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous).fill(DS.Palette.canvas))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusSm, style: .continuous)
                .strokeBorder(invalid ? DS.Palette.danger : focused ? DS.Palette.focusRing
                              : hovering ? DS.Palette.textPlaceholder : DS.Palette.border,
                              lineWidth: focused || invalid ? 1.5 : 1))
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusSm + 3, style: .continuous)
                .fill(DS.Palette.focusRing.opacity(focused ? 0.18 : 0)).padding(-3))
            .onHover { hovering = $0 }
            .motion(DS.Motion.fast, value: focused)
    }
}

// MARK: TextField

/// A text field. `onSubmit` runs on Return and when the field loses focus
/// with a change, so a name or a number is never typed and then lost.
struct DSTextField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""
    var monospaced = false
    var invalid = false
    var alignment: TextAlignment = .leading
    /// Takes the keyboard as it appears, for the one field a sheet is for.
    var autofocus = false
    var onSubmit: (() -> Void)?
    /// Return in the field only (not leaving it): a sheet's main button.
    var onReturn: (() -> Void)?
    @FocusState private var focused: Bool
    @State private var atFocus = ""

    var body: some View {
        TextField(label, text: $text, prompt: Text(prompt).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textPlaceholder))
            .textFieldStyle(.plain)
            .labelsHidden()
            .multilineTextAlignment(alignment)
            // The placeholder is a sentence in the body face; what is typed
            // (a coordinate, a short name) is code. A field's font also sets
            // its placeholder's, so switch only once there is text.
            .font(monospaced && !text.isEmpty ? DS.TextStyle.code : DS.TextStyle.body)
            .foregroundStyle(DS.Palette.text)
            .focused($focused)
            .scrollsWhileEditing()
            .onSubmit { onSubmit?(); onReturn?() }
            .onChange(of: focused) { _, now in
                if now { atFocus = text } else if text != atFocus { onSubmit?() }
            }
            .modifier(FieldChrome(focused: focused, invalid: invalid))
            .accessibilityLabel(label)
            .onAppear { if autofocus { DispatchQueue.main.async { focused = true } } }
    }
}

/// Keeps what is typed in view. SwiftUI gives a text field a truncating cell
/// that can't scroll (`isScrollable` false) inside a List row or under an
/// explicit truncation mode, and the first time a window edits such a field
/// AppKit sizes the field editor's text container to the field: typing past
/// the edge keeps the caret stuck at the right and the new text hidden
/// (betterlink's Link Rules editor, traced on macOS 27.2, 2026-12-09). Setting
/// `isScrollable` doesn't last (SwiftUI resets it), so this widens the field
/// editor when editing starts or the caret moves. Every text field wears it;
/// `TextFieldsScrollTests` checks.
extension View {
    func scrollsWhileEditing() -> some View { background(ScrollsWhileEditing()) }
}

private struct ScrollsWhileEditing: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { FieldEditorWidener() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Sits behind one text field (same frame) and widens that field's editor.
final class FieldEditorWidener: NSView {
    private var tokens: [NSObjectProtocol] = []

    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = []
        guard window != nil else { return }
        let names: [Notification.Name] = [NSControl.textDidBeginEditingNotification, NSTextView.didChangeSelectionNotification]
        tokens = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                let field = (note.object as? NSTextField)
                    ?? ((note.object as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSTextField : nil })
                if let field { self?.widenEditor(of: field) }
            }
        }
    }

    func widenEditor(of field: NSTextField) {
        guard window != nil, field.window === window,
              let editor = field.currentEditor() as? NSTextView, let container = editor.textContainer else { return }
        // Only the field this view sits behind.
        let mine = convert(bounds, to: nil)
        guard field.convert(field.bounds, to: nil).contains(NSPoint(x: mine.midX, y: mine.midY)),
              container.widthTracksTextView || container.size.width < 10_000 else { return }
        container.widthTracksTextView = false
        container.size = NSSize(width: 40_000, height: container.size.height)
        editor.isHorizontallyResizable = true
        editor.maxSize = NSSize(width: 40_000, height: editor.maxSize.height)
        editor.sizeToFit()
    }
}

// MARK: Select

/// A pop-up choice drawn as a field with a chevron. The menu itself is the
/// system's (it floats above every window); the control is ours.
struct DSSelect<Label: View, Content: View>: View {
    let accessibility: String
    @ViewBuilder let content: Content
    @ViewBuilder let label: Label
    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: DS.Space.space2) {
                label.lineLimit(1).foregroundStyle(DS.Palette.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: DS.text(9), weight: .bold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .modifier(FieldChrome(focused: false))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(accessibility)
    }
}

/// A Select over a set of values.
struct DSPicker<Value: Hashable>: View {
    let accessibility: String
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    var body: some View {
        DSSelect(accessibility: accessibility) {
            ForEach(options, id: \.self) { v in
                Button { selection = v } label: {
                    if v == selection { Label(title(v), systemImage: "checkmark") } else { Text(title(v)) }
                }
            }
        } label: {
            Text(title(selection)).font(DS.TextStyle.body)
        }
    }
}

// MARK: Toggle

/// A switch, label on the left: the accent when on, border when off.
struct DSToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { DSToggleBody(configuration: configuration) }
}

private struct DSToggleBody: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.labelsVisibility) private var labelsVisibility
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: DS.Space.space3) {
                if labelsVisibility != .hidden {
                    configuration.label.font(DS.TextStyle.body).foregroundStyle(DS.Palette.text)
                    Spacer(minLength: 0)
                }
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? DS.Palette.accent : DS.Palette.border)
                        .frame(width: DS.scaled(34), height: DS.scaled(20))
                    Circle().fill(.white).frame(width: DS.scaled(20) - 4, height: DS.scaled(20) - 4).padding(2)
                        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                }
                .opacity(enabled ? 1 : 0.45)
                .motion(DS.Motion.toggle, value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

extension ToggleStyle where Self == DSToggleStyle {
    static var ds: DSToggleStyle { DSToggleStyle() }
}

// MARK: Checkbox

/// A square check for choosing several things from a list (ready-made sets).
struct DSCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: DS.Space.space3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(configuration.isOn ? DS.Palette.accent : DS.Palette.panel)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(configuration.isOn ? DS.Palette.accent : DS.Palette.borderStrong, lineWidth: 1)
                    if configuration.isOn {
                        Image(systemName: "checkmark").font(.system(size: DS.text(10), weight: .bold)).foregroundStyle(DS.Palette.onAccent)
                    }
                }
                .frame(width: DS.scaled(16), height: DS.scaled(16))
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}

extension ToggleStyle where Self == DSCheckboxStyle {
    static var dsCheckbox: DSCheckboxStyle { DSCheckboxStyle() }
}
