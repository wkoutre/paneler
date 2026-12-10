import AppKit
import PanelerCore

/// Keyboard hints on screen: a small label of letters on every control of
/// the window you're using. Typing a label presses its control; Shift on the
/// last letter clicks it with the mouse instead. Escape, a click anywhere, or
/// switching apps closes the hints.
///
/// One clear, borderless panel per display covers the screen without taking
/// clicks. The panel on the window's display takes the keyboard without
/// making Paneler the active app (as the Save Layout panel does), so the app
/// you're in stays in front and gets the press.
@MainActor
final class HintsOverlay {
    private var panels: [HintsPanel] = []
    private var session: HintSession?
    private var onPick: ((UIControl, Bool) -> Void)?
    private var onClose: (() -> Void)?

    var isShowing: Bool { !panels.isEmpty }

    /// Shows labels over `controls`. `pick` gets the control and whether to
    /// click it; `close` runs once when the hints go away without a pick.
    func show(_ controls: [UIControl], pick: @escaping (UIControl, Bool) -> Void, close: @escaping () -> Void) {
        dismiss(cancelled: true)
        guard !controls.isEmpty else { close(); return }
        session = HintSession(controls)
        onPick = pick
        onClose = close
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        var best: (HintsPanel, Int)?
        for screen in NSScreen.screens {
            let panel = HintsPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .popUpMenu
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
            let view = HintsView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.screenOrigin = screen.frame.origin
            view.mainHeight = mainHeight
            view.labels = session!.labels
            panel.contentView = view
            panel.onKey = { [weak self] event in self?.key(event) }
            panel.onResign = { [weak self] in self?.dismiss(cancelled: true) }
            let here = Coordinates.topLeft(fromCocoa: Rect(x: screen.frame.minX, y: screen.frame.minY, w: screen.frame.width, h: screen.frame.height),
                                              mainHeight: mainHeight)
            let count = controls.filter { here.intersection($0.frame) != nil }.count
            guard count > 0 else { continue }
            panels.append(panel)
            if best == nil || count > best!.1 { best = (panel, count) }
        }
        for p in panels { p.orderFrontRegardless() }
        best?.0.makeKeyAndOrderFront(nil)
    }

    private func key(_ event: NSEvent) {
        guard var s = session else { return }
        let outcome: HintSession.Outcome
        switch event.keyCode {
        case 53: dismiss(cancelled: true); return // Escape
        case 51, 117: outcome = s.backspace() // Delete, Forward Delete
        default:
            // Any shortcut (Command, Control, Option) closes the hints.
            if !event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                dismiss(cancelled: true)
                return
            }
            guard let ch = event.charactersIgnoringModifiers?.first, ch.isLetter, ch.isASCII else { return }
            outcome = s.type(ch)
        }
        session = s
        switch outcome {
        case .narrowed(let typed):
            for p in panels { (p.contentView as? HintsView)?.typed = typed }
        case .picked(let control):
            let click = event.modifierFlags.contains(.shift)
            let pick = onPick
            onClose = nil
            dismiss(cancelled: false)
            pick?(control, click)
        case .noMatch:
            NSSound.beep()
        case .cancel:
            dismiss(cancelled: true)
        }
    }

    func dismiss(cancelled: Bool) {
        guard !panels.isEmpty || session != nil else { return }
        let all = panels
        panels = []
        session = nil
        onPick = nil
        for p in all {
            p.onResign = nil
            p.orderOut(nil)
        }
        let close = onClose
        onClose = nil
        if cancelled { close?() }
    }
}

/// Takes the keyboard while the app in front stays active.
final class HintsPanel: NSPanel {
    var onKey: ((NSEvent) -> Void)?
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) { onKey?(event) }
    // Shortcuts arrive here first: they close the hints.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        onKey?(event)
        return true
    }
    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

/// The labels, drawn at the left edge of each control, vertically centred.
/// Typed letters dim; labels that no longer match disappear.
final class HintsView: NSView {
    var labels: [String: UIControl] = [:]
    var typed = "" { didSet { needsDisplay = true } }
    var screenOrigin = CGPoint.zero
    var mainHeight: Double = 0

    override var isFlipped: Bool { false }

    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)

    override func draw(_ dirtyRect: NSRect) {
        let fill = NSColor(DS.Palette.accent)
        let ink = NSColor(DS.Palette.onAccent)
        let dim = ink.withAlphaComponent(0.55)
        let edge = NSColor.black.withAlphaComponent(0.35)
        for (label, control) in labels where label.hasPrefix(typed) {
            let cocoa = Coordinates.cocoa(fromTopLeft: control.frame, mainHeight: mainHeight)
            let text = NSMutableAttributedString(string: label, attributes: [.font: Self.font, .foregroundColor: ink])
            text.addAttribute(.foregroundColor, value: dim, range: NSRange(location: 0, length: typed.count))
            let size = text.size()
            let w: CGFloat = ceil(size.width) + 8, h: CGFloat = ceil(size.height) + 2
            var x = CGFloat(cocoa.x) - screenOrigin.x - 2
            var y = CGFloat(cocoa.y) - screenOrigin.y + (CGFloat(cocoa.h) - h) / 2
            x = min(max(x, 0), bounds.width - w)
            y = min(max(y, 0), bounds.height - h)
            let box = NSRect(x: x, y: y, width: w, height: h)
            let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            fill.setFill()
            path.fill()
            edge.setStroke()
            path.lineWidth = 0.5
            path.stroke()
            text.draw(at: NSPoint(x: box.minX + 4, y: box.minY + 1))
        }
    }
}
