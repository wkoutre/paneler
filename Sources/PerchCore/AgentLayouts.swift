import Foundation

/// Layouts: where each of your apps goes for one set of displays. Saved from
/// the windows as they are, put back by one shortcut or when those displays
/// connect.
extension Agent {
    /// Perch's own windows never go into a layout.
    static let ownBundleID = "com.wkoutre.perch"

    public struct LayoutView: Encodable {
        var id: String
        var name: String
        var shortcut: String?
        var keys: String?
        var auto: Bool
        var screens: [String]
        var windows: [LayoutWindow]
        /// Apps in the layout, in order, once each.
        var apps: [String]
        init(_ l: Layout) {
            id = l.id
            name = l.name
            shortcut = l.shortcut
            keys = l.shortcut.flatMap { try? Shortcut($0) }?.symbols
            auto = l.auto ?? false
            screens = l.screens
            windows = l.windows
            var seen = Set<String>()
            apps = l.windows.compactMap { w in
                let name = w.appName ?? w.app
                return seen.insert(name).inserted ? name : nil
            }
        }
    }

    func layout(_ ref: String, in config: PerchConfig) throws -> Layout {
        if let l = config.layout(ref) { return l }
        if let l = config.layouts.first(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) { return l }
        throw PerchError(.unknownLayout, "There's no layout \"\(ref)\".", hint: "Run `perch layouts list`.")
    }

    func layoutIndex(_ ref: String, in config: PerchConfig) throws -> Int {
        let l = try layout(ref, in: config)
        return config.layouts.firstIndex { $0.id == l.id }!
    }

    /// Who already has this shortcut, position or layout, other than `except`.
    static func shortcutOwner(_ s: Shortcut, in config: PerchConfig, except: String? = nil) -> (name: String, clear: String)? {
        if let p = config.positions.first(where: { $0.id != except && $0.shortcut.flatMap { try? Shortcut($0) } == s }) {
            return (p.name, "perch positions shortcut clear \(p.id)")
        }
        if let l = config.layouts.first(where: { "layout:\($0.id)" != except && $0.shortcut.flatMap { try? Shortcut($0) } == s }) {
            return (l.name, "perch layouts shortcut clear \(l.id)")
        }
        if let a = Action.allCases.first(where: { $0.hotKeyID != except && config.shortcuts[$0.rawValue].flatMap { try? Shortcut($0) } == s }) {
            return (a.name, "perch shortcuts clear \(a.rawValue)")
        }
        return nil
    }

    // MARK: - Save

    public struct Saved: Encodable {
        var layout: LayoutView
        var created: Bool
        /// Displays Perch named while saving, because they had no name yet.
        var namedDisplays: [String]
        /// Windows left out, and why (minimized, full screen).
        var skipped: [Skipped]
    }

    public struct Skipped: Encodable {
        var app: String
        var title: String
        var reason: String
    }

    func layoutsSave(_ input: Input) throws -> Saved {
        guard system.hasAccessibility() else {
            throw PerchError(.noAccessibility, "Perch isn't allowed to see windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Perch.")
        }
        let ref = try input.requireString("layout")
        let onlyApps = try input.stringList("apps").map { $0.lowercased() }
        let displays = try system.displays()
        let live = try system.windows(app: nil)
        var skipped: [Skipped] = []
        var picked: [WindowInfo] = []
        for w in live where (w.bundleID ?? "") != Agent.ownBundleID {
            if !onlyApps.isEmpty, !onlyApps.contains(w.app.lowercased()), !onlyApps.contains((w.bundleID ?? "").lowercased()) { continue }
            if w.minimized { skipped.append(Skipped(app: w.app, title: w.title, reason: "minimized")); continue }
            if w.fullscreen { skipped.append(Skipped(app: w.app, title: w.title, reason: "full screen")); continue }
            picked.append(w)
        }
        guard !picked.isEmpty else {
            throw PerchError(.noWindow, "There are no windows to save.", hint: "Open the apps you want in the layout, put them where you like, then save again.")
        }
        var result: Saved?
        try changing { config in
            var named: [String] = []
            var keys = DisplayMatcher.assign(config.displays, to: displays)
            for d in displays where keys[d.id] == nil {
                let k = Agent.suggestedKey(for: d, in: config)
                config.displays[k] = DisplayEntry(title: d.name.isEmpty ? nil : d.name,
                                                  match: DisplayMatcher.fingerprint(of: d, among: displays), lastSize: d.size)
                keys[d.id] = k
                named.append(k)
            }
            for d in displays { config.displays[keys[d.id]!]?.lastSize = d.size }
            let windows: [LayoutWindow] = picked.compactMap { w in
                guard let d = displayFor(window: w.frame, in: displays), let key = keys[d.id] else { return nil }
                let r = w.frame.relative(to: d.frame).rounded
                return LayoutWindow(app: w.bundleID ?? w.app, appName: w.app, title: w.title.isEmpty ? nil : w.title,
                                    display: key, x: r.x, y: r.y, w: r.w, h: r.h, size: d.size, desktop: w.desktop)
            }
            let screens = displays.compactMap { keys[$0.id] }.sorted()
            var created = false
            let i: Int
            if let existing = try? self.layoutIndex(ref, in: config) {
                i = existing
                config.layouts[i].windows = windows
                config.layouts[i].screens = screens
            } else {
                let id = Validation.isSlug(ref) ? ref : Validation.slug(from: ref)
                guard config.layout(id) == nil else { throw PerchError(.layoutExists, "There's already a layout \"\(id)\".") }
                config.layouts.append(Layout(id: id, name: try input.string("name") ?? ref, screens: screens, windows: windows))
                i = config.layouts.count - 1
                created = true
            }
            if let s = try input.string("shortcut") {
                let shortcut = try Shortcut(s)
                if let other = Agent.shortcutOwner(shortcut, in: config, except: "layout:\(config.layouts[i].id)") {
                    throw PerchError(.shortcutTaken, "\(shortcut) is already the shortcut for \(other.name).", hint: "Clear it there first with `\(other.clear)`.")
                }
                config.layouts[i].shortcut = shortcut.description
            }
            if let auto = try input.bool("auto") { config.layouts[i].auto = auto ? true : nil }
            result = Saved(layout: LayoutView(config.layouts[i]), created: created, namedDisplays: named, skipped: skipped)
        }
        return result!
    }

    // MARK: - Apply

    public struct Applied: Encodable {
        var layout: String
        var moved: [Placed]
        /// Saved windows Perch couldn't place, and why.
        var missing: [Missing]
        var dryRun: Bool
    }

    public struct Placed: Encodable {
        var app: String
        var title: String
        var window: UInt32
        var display: String
        var requested: Rect
        var actual: Rect?
        var clamped: Bool
    }

    public struct Missing: Encodable {
        var app: String
        var title: String?
        /// notRunning, noWindow, displayNotConnected, fullscreen, failed
        var reason: String
        /// The Desktop it was on when saved, when that's known.
        var desktop: Int?
        var message: String
    }

    /// Pairs each saved window with a live one: same app and title first, then
    /// the app's other windows in front-to-back order.
    static func match(_ saved: [LayoutWindow], to live: [WindowInfo]) -> [Int: WindowInfo] {
        func sameApp(_ s: LayoutWindow, _ w: WindowInfo) -> Bool {
            (w.bundleID ?? w.app).caseInsensitiveCompare(s.app) == .orderedSame
        }
        var used = Set<UInt32>()
        var result: [Int: WindowInfo] = [:]
        for (i, s) in saved.enumerated() {
            guard let title = s.title else { continue }
            if let w = live.first(where: { !used.contains($0.id) && sameApp(s, $0) && $0.title == title }) {
                result[i] = w
                used.insert(w.id)
            }
        }
        // Then the app's windows on the Desktop it was saved on, when macOS
        // says, so pressing the shortcut on each Desktop fills that Desktop's.
        for (i, s) in saved.enumerated() where result[i] == nil && s.desktop != nil {
            if let w = live.first(where: { !used.contains($0.id) && sameApp(s, $0) && $0.desktop == s.desktop }) {
                result[i] = w
                used.insert(w.id)
            }
        }
        for (i, s) in saved.enumerated() where result[i] == nil {
            if let w = live.first(where: { !used.contains($0.id) && sameApp(s, $0) }) {
                result[i] = w
                used.insert(w.id)
            }
        }
        return result
    }

    /// Where a saved window goes on the display it names, scaled to the
    /// display's share when its resolution changed since saving.
    static func target(_ s: LayoutWindow, on d: DisplayInfo) -> Rect {
        var r = Rect(x: s.x, y: s.y, w: s.w, h: s.h)
        if let text = s.size, text != d.size, let was = DisplaySize(text) {
            let sx = d.frame.w / Double(was.width), sy = d.frame.h / Double(was.height)
            r = Rect(x: r.x * sx, y: r.y * sy, w: r.w * sx, h: r.h * sy)
        }
        return Rect(x: d.frame.x + r.x, y: d.frame.y + r.y, w: r.w, h: r.h).rounded
    }

    func layoutsApply(_ input: Input) throws -> Applied {
        let config = try store.load()
        let l = try layout(try input.requireString("layout"), in: config)
        return try apply(layout: l, config: config, dryRun: try input.bool("dryRun") ?? false)
    }

    public func apply(layout l: Layout, config: PerchConfig, dryRun: Bool) throws -> Applied {
        guard system.hasAccessibility() else {
            throw PerchError(.noAccessibility, "Perch isn't allowed to move windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Perch.")
        }
        let displays = try system.displays()
        let live = try system.windows(app: nil).filter { !$0.minimized && ($0.bundleID ?? "") != Agent.ownBundleID }
        let pairs = Agent.match(l.windows, to: live)
        var moved: [Placed] = []
        var missing: [Missing] = []
        for (i, s) in l.windows.enumerated() {
            let name = s.appName ?? s.app
            guard let w = pairs[i] else {
                let running = live.contains { ($0.bundleID ?? $0.app).caseInsensitiveCompare(s.app) == .orderedSame }
                let where_ = s.desktop.map { " It was on Desktop \($0); windows on other Desktops can't be reached until you switch to them." } ?? ""
                missing.append(Missing(app: name, title: s.title, reason: running ? "noWindow" : "notRunning", desktop: s.desktop,
                                       message: running ? "\(name) has fewer windows open here than when the layout was saved.\(where_)"
                                                        : "\(name) has no window on this Desktop.\(where_)"))
                continue
            }
            guard let d = DisplayMatcher.display(for: s.display, entries: config.displays, displays: displays) else {
                missing.append(Missing(app: name, title: s.title, reason: "displayNotConnected", desktop: s.desktop,
                                       message: "\(s.display) isn't connected."))
                continue
            }
            if w.fullscreen {
                missing.append(Missing(app: name, title: w.title, reason: "fullscreen", desktop: s.desktop,
                                       message: "\(name) is in full screen."))
                continue
            }
            let target = Agent.target(s, on: d)
            if dryRun {
                moved.append(Placed(app: name, title: w.title, window: w.id, display: s.display, requested: target, actual: nil, clamped: false))
                continue
            }
            do {
                let actual = try system.setFrame(target, of: w)
                moved.append(Placed(app: name, title: w.title, window: w.id, display: s.display, requested: target,
                                    actual: actual, clamped: !actual.isClose(to: target)))
            } catch let e as PerchError {
                missing.append(Missing(app: name, title: w.title, reason: "failed", desktop: s.desktop, message: e.message))
            }
        }
        return Applied(layout: l.id, moved: moved, missing: missing, dryRun: dryRun)
    }

    /// The layout to put back by itself for the displays connected now: one
    /// with `auto` saved for exactly these displays.
    public func autoLayout() throws -> Layout? {
        let config = try store.load()
        let displays = try system.displays()
        let keys = DisplayMatcher.assign(config.displays, to: displays)
        guard keys.count == displays.count else { return nil }
        let now = keys.values.sorted()
        return config.layouts.first { ($0.auto ?? false) && $0.screens == now }
    }

    // MARK: - Edits

    func layoutsRename(_ input: Input, _ config: inout PerchConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        config.layouts[i].name = try input.requireString("name")
        return LayoutView(config.layouts[i])
    }

    func layoutsRemove(_ input: Input, _ config: inout PerchConfig) throws -> Removed {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        return Removed(removed: config.layouts.remove(at: i).id)
    }

    func layoutsShortcutSet(_ input: Input, _ config: inout PerchConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        let s = try Shortcut(try input.requireString("shortcut"))
        if let other = Agent.shortcutOwner(s, in: config, except: "layout:\(config.layouts[i].id)") {
            throw PerchError(.shortcutTaken, "\(s) is already the shortcut for \(other.name).", hint: "Clear it there first with `\(other.clear)`.")
        }
        config.layouts[i].shortcut = s.description
        return LayoutView(config.layouts[i])
    }

    func layoutsShortcutClear(_ input: Input, _ config: inout PerchConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        config.layouts[i].shortcut = nil
        return LayoutView(config.layouts[i])
    }

    func layoutsAuto(_ input: Input, _ config: inout PerchConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        guard let on = try input.bool("on") else { throw PerchError(.badInput, "Say on or off.", hint: "`perch layouts auto \(config.layouts[i].id) on`") }
        config.layouts[i].auto = on ? true : nil
        return LayoutView(config.layouts[i])
    }

    /// Removes one app's windows from a layout.
    func layoutsForgetApp(_ input: Input, _ config: inout PerchConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        let app = try input.requireString("app")
        let before = config.layouts[i].windows.count
        config.layouts[i].windows.removeAll {
            $0.app.caseInsensitiveCompare(app) == .orderedSame || ($0.appName ?? "").caseInsensitiveCompare(app) == .orderedSame
        }
        guard config.layouts[i].windows.count < before else {
            throw PerchError(.badInput, "\(config.layouts[i].name) has no \(app) windows.", hint: "Run `perch layouts show \(config.layouts[i].id)`.")
        }
        return LayoutView(config.layouts[i])
    }
}
