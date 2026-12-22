import AppKit
import Combine
import PanelerCore
import QuartzCore
import SwiftUI

/// Drag to snap, and restoring a snapped window's size as you drag it away.
/// While you drag another app's window, Paneler watches the
/// pointer: at a screen edge it outlines where the window will go, and with
/// the reveal key held (Shift unless you pick another) it shows your drop
/// zones. Let go and the window snaps there, through the same `zones.drop`
/// command `paneler zones drop` runs.
///
/// It listens with a global NSEvent monitor for the left mouse button and
/// modifier keys: listen-only, it never changes or swallows an event, and
/// needs no Input Monitoring permission. Which window is moving comes from
/// the window list (CGWindowList), not Accessibility, so nothing here waits
/// on another app; the one Accessibility call, the move itself, runs on the
/// agent queue. Paneler's own windows are never moved.
@MainActor
final class DragSnap {
    private let model: Model
    private var monitor: Any?
    private var drag: Drag?
    private let overlay = DropOverlay()
    private var watching: AnyCancellable?

    /// The drag in progress, from the first mouse-dragged event.
    private struct Drag {
        /// Where the button went down, global top-left points.
        var down: CGPoint
        var window: CGWindowID?
        /// The window's frame when the drag started, to tell a move from a resize.
        var start: CGRect?
        /// The window is moving with the pointer (not resizing, not a drag inside it).
        var moving = false
        var lastLook: TimeInterval = 0
        var tiling = SystemTiling.off
        var hit: ZoneHit?
        var revealed = false
    }

    init(model: Model) {
        self.model = model
        // On while drag to snap, or restoring a snapped window's size, is on in paneler.json.
        watching = model.$config.map(\.zones.watchesDrags).removeDuplicates().sink { [weak self] on in
            MainActor.assumeIsolated { on ? self?.start() : self?.stop() }
        }
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        drag = nil
        overlay.hide()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            // The window under the button as it goes down, and its frame then:
            // by the first drag event it may have moved off this point (a
            // title bar is only a few points tall).
            var d = Drag(down: DragSnap.location(event))
            if let w = DragSnap.window(at: d.down) {
                d.window = w.id
                d.start = w.frame
            }
            drag = d
        case .leftMouseDragged:
            guard var d = drag else { return }
            if !d.moving {
                guard look(&d, at: DragSnap.location(event)) else {
                    drag = nil
                    return
                }
            }
            if d.moving { refresh(&d, at: DragSnap.location(event), flags: event.modifierFlags) }
            drag = d
        case .flagsChanged:
            guard var d = drag, d.moving else { return }
            refresh(&d, at: DragSnap.pointer(), flags: event.modifierFlags)
            drag = d
        case .leftMouseUp:
            defer {
                drag = nil
                overlay.hide()
            }
            guard let d = drag, d.moving, d.hit != nil, let window = d.window else { return }
            let p = DragSnap.location(event)
            model.dropWindow(window, at: ScreenPoint(x: p.x, y: p.y), revealed: d.revealed)
        default:
            break
        }
    }

    /// Finds the window under the pointer and whether it moves with it.
    /// False: this drag isn't moving a window Paneler may snap.
    private func look(_ d: inout Drag, at p: CGPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - d.lastLook > 0.03 else { return true }
        d.lastLook = now
        guard let id = d.window, let start = d.start, let frame = DragSnap.frame(of: id) else { return false }
        // Resizing, not moving.
        if abs(frame.width - start.width) > 1 || abs(frame.height - start.height) > 1 { return false }
        if abs(frame.minX - start.minX) > 2 || abs(frame.minY - start.minY) > 2 {
            d.moving = true
            d.tiling = MacTiling.read()
            // A window Paneler snapped gets its old size back as you drag it
            // away, with the point you hold staying under the pointer: where
            // the button went down on the window as it was then. The restore
            // reads the pointer again when it runs.
            if model.config.zones.restoresOnDrag {
                model.unsnapWindow(id, grab: ScreenPoint(x: d.down.x - start.minX, y: d.down.y - start.minY))
            }
            return true
        }
        // A title bar drag moves the window at once: a drag inside a window
        // (selecting text, dragging a file) is let go.
        return hypot(p.x - d.down.x, p.y - d.down.y) < 40
    }

    private func refresh(_ d: inout Drag, at p: CGPoint, flags: NSEvent.ModifierFlags) {
        let config = model.config, screens = model.screens
        guard config.zones.isEnabled else { return }
        let point = ScreenPoint(x: p.x, y: p.y)
        d.revealed = DragSnap.revealed(config.zones.effectiveReveal, flags)
        d.hit = DropZones.hit(at: point, config: config, displays: screens, revealed: d.revealed, system: d.tiling)
        guard let display = DropZones.display(at: point, in: screens) else {
            overlay.hide()
            return
        }
        let zones = d.revealed ? DropZones.zones(on: display, config: config, displays: screens) : []
        overlay.show(on: display, zones: zones, hit: d.hit)
    }

    static func revealed(_ reveal: ZoneReveal, _ flags: NSEvent.ModifierFlags) -> Bool {
        let held = flags.intersection(.deviceIndependentFlagsMask)
        switch reveal {
        case .always: return true
        case .shift: return held.contains(.shift)
        case .option: return held.contains(.option)
        case .control: return held.contains(.control)
        case .command: return held.contains(.command)
        }
    }

    /// Where a mouse event happened, in global top-left points, as
    /// Accessibility and PanelerCore count: the event's own place, not where
    /// the pointer has got to by the time it's handled.
    static func location(_ event: NSEvent) -> CGPoint {
        event.cgEvent?.location ?? pointer()
    }

    /// The pointer now, in global top-left points.
    static func pointer() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// The frontmost ordinary window under `point`, its frame and its app, unless it's Paneler's own.
    static func window(at point: CGPoint) -> (id: CGWindowID, frame: CGRect, owner: pid_t)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let me = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.contains(point) else { continue }
            // The topmost window there is the one being dragged; if it's
            // Paneler's, nothing is.
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != me,
                  let id = info[kCGWindowNumber as String] as? CGWindowID else { return nil }
            return (id, frame, owner)
        }
        return nil
    }

    static func frame(of id: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let bounds = list.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds as CFDictionary)
    }
}

/// macOS's own tiling switches (System Settings › Desktop & Dock › Windows).
/// Read fresh at each drag: someone may have just turned them off. Unset
/// means on, as on a new Mac.
enum MacTiling {
    static let domain = "com.apple.WindowManager" as CFString

    static func read() -> SystemTiling {
        CFPreferencesAppSynchronize(domain)
        func on(_ key: String) -> Bool {
            (CFPreferencesCopyAppValue(key as CFString, domain) as? Bool) ?? true
        }
        return SystemTiling(edges: on("EnableTilingByEdgeDrag"), top: on("EnableTopTilingByEdgeDrag"))
    }

    /// System Settings › Desktop & Dock, where those switches are.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!
}

/// What the overlay draws: your zones on the display under the pointer, and
/// where the window will go.
@MainActor
final class DropOverlayState: ObservableObject {
    @Published var display = Rect(x: 0, y: 0, w: 1, h: 1)
    @Published var zones: [ShownZone] = []
    @Published var hit: ZoneHit?
}

/// One borderless, click-through panel over the display under the pointer.
@MainActor
final class DropOverlay {
    private let state = DropOverlayState()
    private var panel: NSPanel?

    func show(on display: DisplayInfo, zones: [ShownZone], hit: ZoneHit?) {
        guard !zones.isEmpty || hit != nil else {
            hide()
            return
        }
        let panel = self.panel ?? make()
        self.panel = panel
        if state.display != display.frame {
            state.display = display.frame
            let cocoa = Coordinates.cocoa(fromTopLeft: display.frame, mainHeight: CGDisplayBounds(CGMainDisplayID()).height)
            panel.setFrame(NSRect(x: cocoa.x, y: cocoa.y, width: cocoa.w, height: cocoa.h), display: false)
        }
        if state.zones != zones { state.zones = zones }
        if state.hit != hit { state.hit = hit }
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = DS.Motion.toastIn
                panel.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        panel?.orderOut(nil)
        state.hit = nil
        state.zones = []
    }

    private func make() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Above the window being dragged, below the menu bar.
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: DropOverlayView(state: state))
        return panel
    }
}

/// Zones as quiet dashed outlines with their names; the one the window will
/// land in, or an edge's place, as the design system's place: an accent edge
/// on an accent wash.
struct DropOverlayView: View {
    @ObservedObject var state: DropOverlayState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(state.zones, id: \.position) { zone in
                let on = state.hit?.kind == .zone && state.hit?.position == zone.position
                ZoneShape(rect: local(zone.rect), name: zone.name, emphasized: on)
            }
            if let hit = state.hit, hit.kind == .edge {
                ZoneShape(rect: local(hit.target), name: hit.name, emphasized: true)
            }
        }
        .frame(width: state.display.w, height: state.display.h, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeOut(duration: DS.Motion.toastIn), value: state.hit)
    }

    /// A global rect relative to the display's top-left corner.
    func local(_ r: Rect) -> CGRect {
        CGRect(x: r.x - state.display.x, y: r.y - state.display.y, width: r.w, height: r.h).insetBy(dx: 4, dy: 4)
    }
}

struct ZoneShape: View {
    let rect: CGRect
    let name: String
    let emphasized: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.radiusLg, style: .continuous)
        shape
            .fill(DS.Palette.accent.opacity(emphasized ? 0.2 : 0.06))
            .overlay(shape.strokeBorder(DS.Palette.accent.opacity(emphasized ? 1 : 0.55),
                                        style: StrokeStyle(lineWidth: emphasized ? 3 : 1.5, dash: emphasized ? [] : [8, 6])))
            .overlay {
                Text(name)
                    .font(DS.TextStyle.bodyStrong)
                    .foregroundStyle(DS.Palette.text)
                    .lineLimit(1)
                    .padding(.horizontal, DS.Space.space3)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(DS.Palette.raised))
                    .overlay(Capsule().strokeBorder(DS.Palette.borderSubtle, lineWidth: 1))
                    .shadowToken(DS.Shadow.shadowRaised)
                    .opacity(rect.width > 120 && rect.height > 60 ? 1 : 0)
            }
            .frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .offset(x: rect.minX, y: rect.minY)
            .accessibilityHidden(true)
    }
}
