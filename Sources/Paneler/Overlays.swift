import AppKit
import PanelerCore
import QuartzCore
import SwiftUI

/// Small, non-activating panels: they never take focus from the window you're
/// working in.
@MainActor
enum Overlays {
    private static var hud: NSPanel?
    /// Bumped by every toast, so a fade-out still running from the last one
    /// never hides the new one.
    private static var generation = 0
    private static var previews: [NSPanel] = []

    /// A short message near the bottom of the screen with the pointer: a
    /// raised card with a glyph and the words. It fades in while sliding a
    /// few points up (only fades with Reduce Motion), stays a moment, then
    /// fades out. A new toast replaces one still showing.
    static func showHUD(_ text: String, isError: Bool = false) {
        generation += 1
        let mine = generation
        let host = NSHostingView(rootView: ToastView(text: text, status: isError ? .warn : .ok))
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let final = NSRect(x: (area.midX - size.width / 2).rounded(), y: (area.minY + area.height * 0.16).rounded(),
                           width: size.width, height: size.height)
        let panel = hud ?? makePanel(final)
        hud = panel
        panel.contentView = host
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(final.offsetBy(dx: 0, dy: still ? 0 : -8), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = DS.Motion.toastIn
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(final, display: true)
        }
        // Errors stay longer: they usually say what to do.
        let stay: TimeInterval = isError ? 3 : 1.4
        DispatchQueue.main.asyncAfter(deadline: .now() + DS.Motion.toastIn + stay) {
            guard generation == mine else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = DS.Motion.toastOut
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated { if generation == mine { panel.orderOut(nil) } }
            })
        }
    }

    /// Outlines where a position would put a window, for a moment: the
    /// design system's place (accent edge on an accent wash), as in FrameMap.
    static func preview(_ target: Rect) {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoa = Coordinates.cocoa(fromTopLeft: target, mainHeight: mainHeight)
        let panel = makePanel(NSRect(x: cocoa.x, y: cocoa.y, width: cocoa.w, height: cocoa.h))
        panel.contentView = NSHostingView(rootView: PlacePreview())
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 1
        }
        previews.append(panel)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    panel.orderOut(nil)
                    previews.removeAll { $0 === panel }
                }
            })
        }
    }

    private static func makePanel(_ frame: NSRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// A toast: raised, border-subtle, radius-lg and shadow-raised, with the
/// state's glyph beside the words.
struct ToastView: View {
    let text: String
    let status: Status

    /// One line up to 420 pt (at the default text size), then it wraps.
    var textWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: DS.text(13), weight: .medium)
        let one = (text as NSString).size(withAttributes: [.font: font]).width
        return min(ceil(one) + 2, DS.scaled(420))
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
            Image(systemName: status.symbol).foregroundStyle(status.color).accessibilityHidden(true)
            Text(text)
                .font(DS.TextStyle.bodyStrong)
                .foregroundStyle(DS.Palette.text)
                .multilineTextAlignment(.leading)
                .frame(width: textWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DS.Space.space4)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous).fill(DS.Palette.raised))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous)
            .strokeBorder(DS.Palette.borderSubtle, lineWidth: 1))
        .shadowToken(DS.Shadow.shadowRaised)
        // Room for the shadow inside the panel.
        .padding(24)
        .accessibilityElement(children: .combine)
    }
}

/// Where a place is on screen: the FrameMap place, full size.
struct PlacePreview: View {
    var body: some View {
        RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous)
            .fill(DS.Palette.accent.opacity(0.16))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous)
                .strokeBorder(DS.Palette.accent, lineWidth: 3))
    }
}
