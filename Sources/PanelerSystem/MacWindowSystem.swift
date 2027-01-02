import AppKit
import ApplicationServices
import QuartzCore
import PanelerCore

/// PanelerCore's WindowSystem on macOS: displays from CoreGraphics (plus
/// NSScreen for names and the visible area), windows through Accessibility.
///
/// Safe to call from any thread except where noted; the app calls it from one
/// background queue so a hung app can never freeze the menu bar or shortcuts.
/// Every Accessibility call waits at most `timeout` seconds for an app to
/// answer (the system default is several seconds).
public final class MacWindowSystem: WindowSystem, @unchecked Sendable {
    public let timeout: Float
    /// What reading other apps' controls left behind (MacUISystem.swift).
    let uiState = UIState()
    /// Reads an app didn't answer in time (folder jumping reads again).
    let slow = SlowAnswers()

    public init(timeout: Float = 0.3) {
        self.timeout = timeout
    }

    public func hasAccessibility() -> Bool { AXIsProcessTrusted() }

    /// From the window server, so it is where the pointer is at this moment
    /// (Accessibility's window positions lag behind a drag).
    public func pointer() -> ScreenPoint? {
        CGEvent(source: nil).map { ScreenPoint(x: $0.location.x, y: $0.location.y) }
    }

    // MARK: - Displays

    public func displays() throws -> [DisplayInfo] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        let screens = Self.screens()
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height

        return ids.prefix(Int(count)).compactMap { id -> DisplayInfo? in
            // A mirror shows another display's picture: windows can't be put on it.
            if CGDisplayIsInMirrorSet(id) != 0, CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { return nil }
            let bounds = CGDisplayBounds(id)
            let frame = Rect(x: bounds.minX, y: bounds.minY, w: bounds.width, h: bounds.height)
            let screen = screens[id]
            let visible = screen.map { Coordinates.topLeft(fromCocoa: Rect($0.visibleFrame), mainHeight: mainHeight) } ?? frame
            let mode = CGDisplayCopyDisplayMode(id)
            let pixelWidth = mode?.pixelWidth ?? Int(bounds.width)
            let pixelHeight = mode?.pixelHeight ?? Int(bounds.height)
            let scale = mode.map { $0.width > 0 ? Double($0.pixelWidth) / Double($0.width) : 1 } ?? 1
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)
                .flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? }
            let builtin = CGDisplayIsBuiltin(id) != 0
            return DisplayInfo(
                id: id, uuid: uuid, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id), builtin: builtin, main: CGDisplayIsMain(id) != 0,
                name: screen?.name ?? "", frame: frame, visibleFrame: visible,
                pixelWidth: pixelWidth, pixelHeight: pixelHeight, scale: scale
            )
        }
    }

    struct ScreenFacts: Sendable { var name: String; var visibleFrame: CGRect }

    /// NSScreen's names and visible areas, by display id. NSScreen belongs to
    /// the main thread.
    static func screens() -> [CGDirectDisplayID: ScreenFacts] {
        let read: @MainActor () -> [CGDirectDisplayID: ScreenFacts] = {
            var out: [CGDirectDisplayID: ScreenFacts] = [:]
            for s in NSScreen.screens {
                guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
                out[n.uint32Value] = ScreenFacts(name: s.localizedName, visibleFrame: s.visibleFrame)
            }
            return out
        }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }

    // MARK: - Windows

    public func windows(app: String?) throws -> [WindowInfo] {
        try requireTrust()
        var out: [WindowInfo] = []
        let desktops = Desktops.numbers()
        for running in Self.apps(matching: app) {
            let appElement = element(app: running.processIdentifier)
            for w in elements(of: appElement) {
                if var info = info(w, app: running) {
                    info.desktop = Desktops.desktop(of: info.id, numbers: desktops)
                    out.append(info)
                }
            }
        }
        return out
    }

    public func focusedWindow() throws -> WindowInfo {
        try requireTrust()
        guard let (el, app) = try focusedElement() else {
            throw PanelerError(.noWindow, "There's no focused window.", hint: "Click the window you want first, or pass --app or --window.")
        }
        guard let info = info(windowHolding(el), app: app) else {
            throw PanelerError(.noWindow, "\(app.localizedName ?? "The front app") has no window Paneler can move.")
        }
        return info
    }

    public func window(id: UInt32) throws -> WindowInfo {
        try requireTrust()
        guard let (el, app) = find(id: id, pid: nil), let info = info(el, app: app) else {
            throw PanelerError(.noWindow, "There's no window \(id).", hint: "Run `paneler windows list` for ids.")
        }
        return info
    }

    public func setFrame(_ frame: Rect, of window: WindowInfo, animation: SnapAnimation?) throws -> Rect {
        try requireTrust()
        guard let el = element(for: window) else {
            throw PanelerError(.noWindow, "That window is gone.")
        }
        // Held for the whole glide: with the flag on, macOS animates each
        // write itself, and every frame would cut the last one short.
        let hold = EnhancedUIHold(pid: window.pid, timeout: timeout)
        defer { hold.restore() }

        if let animation, !Self.reduceMotion() {
            glide(el, animation)
        }

        // Size, then position, then size again: an app limits a window's size
        // to the display it's on, so a window moving to a bigger display only
        // gets its full size once it's there.
        let size = CGSize(width: frame.w, height: frame.h)
        let origin = CGPoint(x: frame.x, y: frame.y)
        let r1 = set(el, kAXSizeAttribute, size)
        let r2 = set(el, kAXPositionAttribute, origin)
        let r3 = set(el, kAXSizeAttribute, size)
        if r2 != .success && r1 != .success && r3 != .success {
            throw PanelerError(.moveFailed, "\(window.app) didn't let Paneler move its window (error \(r2.rawValue)).",
                             hint: r2 == .cannotComplete ? "The app isn't responding." : nil)
        }
        return readFrame(el) ?? frame
    }

    /// Position, size, position: the window first moves to where the
    /// restored size will sit under the pointer, so while the app takes its
    /// time over the resize the window is already in place (resizing first
    /// left it a frame or more at the old place). Then the place is read
    /// again, since the pointer kept moving during the resize. No second size
    /// write: a drag stays on its display.
    public func resizeHeld(_ window: WindowInfo, w: Double, h: Double, origin: () -> ScreenPoint) throws -> Rect {
        try requireTrust()
        guard let el = element(for: window) else {
            throw PanelerError(.noWindow, "That window is gone.")
        }
        let hold = EnhancedUIHold(pid: window.pid, timeout: timeout)
        defer { hold.restore() }
        let first = origin()
        let r1 = set(el, kAXPositionAttribute, CGPoint(x: first.x, y: first.y))
        let r2 = set(el, kAXSizeAttribute, CGSize(width: w, height: h))
        let then = origin()
        if then != first { _ = set(el, kAXPositionAttribute, CGPoint(x: then.x, y: then.y)) }
        if r1 != .success && r2 != .success {
            throw PanelerError(.moveFailed, "\(window.app) didn't let Paneler resize its window (error \(r2.rawValue)).",
                             hint: r2 == .cannotComplete ? "The app isn't responding." : nil)
        }
        return readFrame(el) ?? Rect(x: then.x, y: then.y, w: w, h: h)
    }

    // MARK: - Snap animation

    /// Moves the window along the animation's path, one frame per display
    /// refresh, then returns; `setFrame` writes the exact frame after it.
    /// Each frame's place comes from the time that has passed, so an app slow
    /// to take a frame makes the glide skip frames, never run long. Runs on
    /// the agent's queue, so the next shortcut waits for the window to land
    /// (and "press again" then reads where it landed).
    func glide(_ el: AXUIElement, _ animation: SnapAnimation) {
        let canResize = settable(el, kAXSizeAttribute)
        let interval = 1 / Double(max(30, Self.refreshRate(at: animation.to)))
        let start = CACurrentMediaTime()
        var current = animation.from
        var tick = start
        while true {
            let elapsed = CACurrentMediaTime() - start
            if elapsed >= animation.duration { break }
            var next = animation.frame(at: elapsed)
            if !canResize { next.w = current.w; next.h = current.h }
            for attribute in SnapAnimation.writes(from: current, to: next) {
                // A refused write (an app busy, or a window at its smallest)
                // leaves the glide going; the final write puts it right.
                switch attribute {
                case .position: _ = set(el, kAXPositionAttribute, CGPoint(x: next.x, y: next.y))
                case .size: _ = set(el, kAXSizeAttribute, CGSize(width: next.w, height: next.h))
                }
            }
            current = next
            // Wait for the next refresh; a frame that took longer is skipped.
            tick += interval
            let now = CACurrentMediaTime()
            while tick < now { tick += interval }
            if tick - start >= animation.duration { break }
            Thread.sleep(forTimeInterval: tick - now)
        }
    }

    func settable(_ el: AXUIElement, _ attribute: String) -> Bool {
        var ok = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(el, attribute as CFString, &ok) == .success && ok.boolValue
    }

    /// The fastest refresh of the display the window goes to (60, or 120 on ProMotion).
    static func refreshRate(at frame: Rect) -> Int {
        let read: @MainActor () -> Int = {
            let mainHeight = NSScreen.screens.first?.frame.height ?? 0
            let target = Coordinates.cocoa(fromTopLeft: frame, mainHeight: mainHeight).cgRect
            let screen = NSScreen.screens.max { a, b in
                a.frame.intersection(target).area < b.frame.intersection(target).area
            }
            return screen?.maximumFramesPerSecond ?? 60
        }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }

    /// System Settings › Accessibility › Display › Reduce motion: then windows jump.
    public static func reduceMotion() -> Bool {
        let read: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }

    // MARK: - Accessibility helpers

    func requireTrust() throws {
        guard AXIsProcessTrusted() else {
            throw PanelerError(.noAccessibility, "Paneler isn't allowed to move windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Paneler.")
        }
    }

    func element(app pid: pid_t) -> AXUIElement {
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, timeout)
        return el
    }

    func copy(_ el: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var v: CFTypeRef?
        let began = ProcessInfo.processInfo.systemUptime
        let error = AXUIElementCopyAttributeValue(el, attribute as CFString, &v)
        // The same error at once means an app that never answers any of this.
        if error == .cannotComplete, ProcessInfo.processInfo.systemUptime - began > Double(timeout) / 2 { slow.add() }
        return error == .success ? v : nil
    }

    func set(_ el: AXUIElement, _ attribute: String, _ value: CGSize) -> AXError {
        var v = value
        guard let ax = AXValueCreate(.cgSize, &v) else { return .failure }
        return AXUIElementSetAttributeValue(el, attribute as CFString, ax)
    }

    func set(_ el: AXUIElement, _ attribute: String, _ value: CGPoint) -> AXError {
        var v = value
        guard let ax = AXValueCreate(.cgPoint, &v) else { return .failure }
        return AXUIElementSetAttributeValue(el, attribute as CFString, ax)
    }

    func readFrame(_ el: AXUIElement) -> Rect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = copy(el, kAXPositionAttribute), let sv = copy(el, kAXSizeAttribute),
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID(),
              AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) else { return nil }
        return Rect(x: p.x, y: p.y, w: s.width, h: s.height)
    }

    /// The app's windows that are real windows (not sheets, popovers, or the
    /// invisible helper windows some apps keep).
    func elements(of app: AXUIElement) -> [AXUIElement] {
        guard let list = copy(app, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return list.filter { w in
            (copy(w, kAXRoleAttribute) as? String) == kAXWindowRole
                && ["AXStandardWindow", "AXDialog"].contains(copy(w, kAXSubroleAttribute) as? String ?? "")
        }
    }

    /// Every window of the app, panels and borderless ones too. `elements(of:)`
    /// is for choosing among an app's windows; a window already named, by its
    /// id or by being the focused one, is found here whatever its kind.
    func anyWindows(of app: AXUIElement) -> [AXUIElement] {
        copy(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }

    func focusedWindows(of app: AXUIElement) -> [AXUIElement] {
        [kAXFocusedWindowAttribute, kAXMainWindowAttribute].compactMap { copy(app, $0).map { windowHolding($0 as! AXUIElement) } }
    }

    /// A sheet moves with the window it is attached to: that window. Anything else: itself.
    func windowHolding(_ el: AXUIElement) -> AXUIElement {
        guard (copy(el, kAXRoleAttribute) as? String) == kAXSheetRole, let parent = copy(el, kAXParentAttribute),
              CFGetTypeID(parent) == AXUIElementGetTypeID() else { return el }
        return parent as! AXUIElement
    }

    func info(_ el: AXUIElement, app: NSRunningApplication) -> WindowInfo? {
        guard let frame = readFrame(el) else { return nil }
        return WindowInfo(
            id: Self.number(of: el) ?? 0, pid: app.processIdentifier, app: app.localizedName ?? app.bundleIdentifier ?? "?",
            bundleID: app.bundleIdentifier, title: copy(el, kAXTitleAttribute) as? String ?? "", frame: frame,
            fullscreen: (copy(el, "AXFullScreen") as? Bool) ?? false,
            minimized: (copy(el, kAXMinimizedAttribute) as? Bool) ?? false
        )
    }

    /// The focused window of the app in front. Throws when Paneler's own window
    /// is in front: Paneler never moves its own windows (see FrontWindow).
    func focusedElement() throws -> (AXUIElement, NSRunningApplication)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, timeout)
        var focused: pid_t = 0
        if let app = copy(system, kAXFocusedApplicationAttribute) {
            AXUIElementGetPid(app as! AXUIElement, &focused)
        }
        let pid: pid_t
        // The frontmost app is asked (a hop to the main thread) only when
        // Accessibility names no app, or names Paneler.
        let frontmost = focused == 0 || focused == getpid() ? Self.frontmost()?.processIdentifier : nil
        switch FrontWindow.of(focused: focused, frontmost: frontmost, own: getpid()) {
        case .app(let p): pid = p
        case .paneler: throw FrontWindow.panelerInFront
        case .none: return nil
        }
        guard let running = NSRunningApplication(processIdentifier: pid) else { return nil }
        let appEl = element(app: pid)
        if let w = copy(appEl, kAXFocusedWindowAttribute) { return (w as! AXUIElement, running) }
        if let w = copy(appEl, kAXMainWindowAttribute) { return (w as! AXUIElement, running) }
        return elements(of: appEl).first.map { ($0, running) }
    }

    func find(id: UInt32, pid: pid_t?) -> (AXUIElement, NSRunningApplication)? {
        if pid == getpid() { return nil } // Never Paneler: see FrontWindow.
        let apps = pid.flatMap { NSRunningApplication(processIdentifier: $0) }.map { [$0] } ?? Self.apps(matching: nil)
        for app in apps {
            let el = element(app: app.processIdentifier)
            if let w = anyWindows(of: el).first(where: { Self.number(of: $0) == id }) { return (w, app) }
            // Some apps leave a panel out of their window list. Asked only of
            // the app in front, the one whose focused window a command names.
            if pid != nil || app == apps.first,
               let w = focusedWindows(of: el).first(where: { Self.number(of: $0) == id }) { return (w, app) }
        }
        return nil
    }

    /// The live element for a window Paneler described earlier: by window
    /// number, else (macOS didn't give one) by title and frame.
    func element(for window: WindowInfo) -> AXUIElement? {
        if window.pid == getpid() { return nil } // Never Paneler: see FrontWindow.
        if window.id != 0, let (el, _) = find(id: window.id, pid: window.pid) { return el }
        let app = element(app: window.pid)
        let candidates = anyWindows(of: app) + focusedWindows(of: app)
        return candidates.first { (copy($0, kAXTitleAttribute) as? String ?? "") == window.title && readFrame($0) == window.frame }
            ?? candidates.first { readFrame($0) == window.frame }
    }

    static func apps(matching query: String?) -> [NSRunningApplication] {
        let read: @MainActor () -> [NSRunningApplication] = {
            let front = NSWorkspace.shared.frontmostApplication
            // Never Paneler: see FrontWindow.
            var apps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.processIdentifier != getpid()
            }
            if let q = query?.lowercased(), !q.isEmpty {
                apps = apps.filter {
                    $0.bundleIdentifier?.lowercased() == q || ($0.localizedName?.lowercased().contains(q) ?? false)
                }
                // An exact name beats a partial one ("Code" vs "Xcode").
                let exact = apps.filter { $0.localizedName?.lowercased() == q }
                if !exact.isEmpty { apps = exact }
            }
            // Front app first.
            return apps.filter { $0 == front } + apps.filter { $0 != front }
        }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }

    static func frontmost() -> NSRunningApplication? {
        if Thread.isMainThread { return MainActor.assumeIsolated { NSWorkspace.shared.frontmostApplication } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { NSWorkspace.shared.frontmostApplication } }
    }

    /// The window's window-server number. No public API gives it; looked up by
    /// name and never linked, so a macOS without it gives nil instead of crashing.
    static func number(of el: AXUIElement) -> UInt32? {
        var n = CGWindowID(0)
        guard let get = getWindow, get(el, &n) == .success, n != 0 else { return nil }
        return n
    }

    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetWindow.self) }
}

extension CGRect {
    fileprivate var area: CGFloat { isNull ? 0 : width * height }
}

extension Rect {
    init(_ r: CGRect) { self.init(x: r.minX, y: r.minY, w: r.width, h: r.height) }
    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// Turns an app's AXEnhancedUserInterface off for one move and back on after.
///
/// Some assistive apps turn the flag on, and with it on macOS animates every
/// size and position change over about 250 ms, so the second change cuts the
/// first short and the window lands in the wrong place (found and fixed in
/// betterlink's sidebar). Left alone while VoiceOver or Switch Control runs:
/// then the flag is theirs. The set is always read back: Chromium on macOS 27
/// answers with an error and takes it anyway.
final class EnhancedUIHold {
    private static let attribute = "AXEnhancedUserInterface" as CFString
    private let app: AXUIElement?

    init(pid: pid_t, timeout: Float) {
        guard !EnhancedUIHold.assistiveTechnologyRunning() else { app = nil; return }
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, timeout)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, Self.attribute, &v) == .success, (v as? Bool) == true else { app = nil; return }
        AXUIElementSetAttributeValue(el, Self.attribute, kCFBooleanFalse)
        app = el
    }

    func restore() {
        guard let app else { return }
        for _ in 0..<2 {
            AXUIElementSetAttributeValue(app, Self.attribute, kCFBooleanTrue)
            var v: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, Self.attribute, &v) == .success, (v as? Bool) == true { return }
        }
    }

    static func assistiveTechnologyRunning() -> Bool {
        let read: @MainActor () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }
}
