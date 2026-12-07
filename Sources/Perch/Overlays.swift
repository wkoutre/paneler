import AppKit
import PerchCore

/// Small, non-activating panels: they never take focus from the window you're
/// working in.
@MainActor
enum Overlays {
    private static var hud: NSPanel?
    private static var hudTimer: Timer?
    private static var previews: [NSPanel] = []

    /// A short message near the bottom of the screen with the mouse.
    static func showHUD(_ text: String, isError: Bool = false) {
        hud?.orderOut(nil)
        hudTimer?.invalidate()

        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 3
        label.preferredMaxLayoutWidth = 420

        let icon = NSImageView(image: NSImage(systemSymbolName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                                              accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = isError ? .systemOrange : .controlAccentColor
        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 18)

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        let size = stack.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let frame = NSRect(x: area.midX - size.width / 2, y: area.minY + area.height * 0.18, width: size.width, height: size.height)

        let panel = makePanel(frame)
        panel.contentView = effect
        panel.orderFrontRegardless()
        hud = panel
        hudTimer = Timer.scheduledTimer(withTimeInterval: isError ? 3 : 1.4, repeats: false) { _ in
            MainActor.assumeIsolated {
                hud?.orderOut(nil)
                hud = nil
            }
        }
    }

    /// Outlines where a position would put a window, for a moment.
    static func preview(_ target: Rect) {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoa = Coordinates.cocoa(fromTopLeft: target, mainHeight: mainHeight)
        let panel = makePanel(NSRect(x: cocoa.x, y: cocoa.y, width: cocoa.w, height: cocoa.h))
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        box.layer?.borderColor = NSColor.controlAccentColor.cgColor
        box.layer?.borderWidth = 3
        box.layer?.cornerRadius = 10
        panel.contentView = box
        panel.orderFrontRegardless()
        previews.append(panel)
        Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { _ in
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                previews.removeAll { $0 === panel }
            }
        }
    }

    private static func makePanel(_ frame: NSRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        return panel
    }
}
