import Foundation

/// Layouts: where each of your apps goes for one set of displays. Saved from
/// the windows as they are, put back by one shortcut or when those displays
/// connect.
extension Agent {
    /// Paneler's own windows never go into a layout.
    static let ownBundleID = "com.wkoutre.perch"

    public struct LayoutView: Codable, Sendable {
        public var id: String
        public var name: String
        public var shortcut: String?
        public var keys: String?
        public var auto: Bool
        public var screens: [String]
        public var windows: [LayoutWindow]
        /// Apps in the layout, in order, once each.
        public var apps: [String]
        /// Its shortcut is one of macOS's own.
        public var warning: String?
        public init(_ l: Layout) {
            warning = Shortcut.systemUse(l.shortcut)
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

    func layout(_ ref: String, in config: PanelerConfig) throws -> Layout {
        if let l = config.layout(ref) { return l }
        if let l = config.layouts.first(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) { return l }
        throw PanelerError(.unknownLayout, "There's no layout \"\(ref)\".", hint: "Run `paneler layouts list`.")
    }

    func layoutIndex(_ ref: String, in config: PanelerConfig) throws -> Int {
        let l = try layout(ref, in: config)
        return config.layouts.firstIndex { $0.id == l.id }!
    }

    /// Who already has this shortcut, position or layout, other than `except`.
    static func shortcutOwner(_ s: Shortcut, in config: PanelerConfig, except: String? = nil) -> (name: String, clear: String)? {
        if let p = config.positions.first(where: { $0.id != except && $0.shortcut.flatMap { try? Shortcut($0) } == s }) {
            return (p.name, "paneler positions shortcut clear \(p.id)")
        }
        if let l = config.layouts.first(where: { "layout:\($0.id)" != except && $0.shortcut.flatMap { try? Shortcut($0) } == s }) {
            return (l.name, "paneler layouts shortcut clear \(l.id)")
        }
        if let a = Action.allCases.first(where: { $0.hotKeyID != except && config.shortcuts[$0.rawValue].flatMap { try? Shortcut($0) } == s }) {
            return (a.name, "paneler shortcuts clear \(a.rawValue)")
        }
        return nil
    }

    /// SHORTCUT_TAKEN when a position, layout or action other than `except` has it.
    static func requireFree(_ s: Shortcut, in config: PanelerConfig, except: String? = nil) throws {
        if let other = shortcutOwner(s, in: config, except: except) {
            throw PanelerError(.shortcutTaken, "\(s) is already the shortcut for \(other.name).",
                             hint: "Clear it there first with `\(other.clear)`.")
        }
    }

    // MARK: - Names

    /// Commands find a position or layout by id, then by name whatever its
    /// case, so a name that is another one's name or id would hide one of them.
    static func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(b.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    static func position(called name: String, in config: PanelerConfig, except: String? = nil) -> Position? {
        config.positions.first { $0.id != except && (sameName($0.name, name) || sameName($0.id, name)) }
    }

    static func layout(called name: String, in config: PanelerConfig, except: String? = nil) -> Layout? {
        config.layouts.first { $0.id != except && (sameName($0.name, name) || sameName($0.id, name)) }
    }

    /// POSITION_EXISTS when another position answers to `name`, or to a new position's `id`.
    static func requireFreeName(_ name: String, id: String? = nil, in config: PanelerConfig, except: String? = nil) throws {
        for taken in [name, id].compactMap({ $0 }) {
            guard let other = position(called: taken, in: config, except: except) else { continue }
            throw PanelerError(.positionExists, "\"\(taken)\" is already the name or id of the position \"\(other.name)\" (\(other.id)).",
                             hint: "Pick another name.")
        }
    }

    static func requireFreeLayoutName(_ name: String, id: String? = nil, in config: PanelerConfig, except: String? = nil) throws {
        for taken in [name, id].compactMap({ $0 }) {
            guard let other = layout(called: taken, in: config, except: except) else { continue }
            throw PanelerError(.layoutExists, "\"\(taken)\" is already the name or id of the layout \"\(other.name)\" (\(other.id)).",
                             hint: "Pick another name.")
        }
    }

    /// `name`, or "name 2", "name 3"... when a position other than `except` has it.
    static func freeName(_ name: String, in config: PanelerConfig, except: String? = nil) -> String {
        var free = name, n = 1
        while position(called: free, in: config, except: except) != nil {
            n += 1
            free = "\(name) \(n)"
        }
        return free
    }

    // MARK: - Save

    public struct Saved: Codable, Sendable {
        public var layout: LayoutView
        public var created: Bool
        /// Displays Paneler named while saving, because they had no name yet.
        public var namedDisplays: [String]
        /// Windows left out, and why (minimized, full screen).
        public var skipped: [Skipped]
        /// What saving changes in a layout that already existed: each window
        /// added, gone or moved, and how many stayed. Nil for a new layout.
        public var changes: Changes?
        /// Nothing was written: what saving would do.
        public var dryRun: Bool

        public init(layout: LayoutView, created: Bool, namedDisplays: [String] = [], skipped: [Skipped] = [],
                    changes: Changes? = nil, dryRun: Bool = false) {
            self.layout = layout
            self.created = created
            self.namedDisplays = namedDisplays
            self.skipped = skipped
            self.changes = changes
            self.dryRun = dryRun
        }
    }

    public struct Skipped: Codable, Sendable {
        public var app: String
        public var title: String
        public var reason: String
    }

    /// The difference between what a layout remembers and the windows now.
    public struct Changes: Codable, Equatable, Sendable {
        public var added: [Change]
        public var removed: [Change]
        public var moved: [Change]
        /// Windows that stay where the layout already had them.
        public var unchanged: Int
        public var isEmpty: Bool { added.isEmpty && removed.isEmpty && moved.isEmpty }

        public init(added: [Change], removed: [Change], moved: [Change], unchanged: Int) {
            self.added = added
            self.removed = removed
            self.moved = moved
            self.unchanged = unchanged
        }
    }

    public struct Change: Codable, Equatable, Sendable {
        public var app: String
        public var title: String?
        /// The display it's on now (added, moved) or was on (removed).
        public var display: String
        /// For moved: the display it was on, when that changed.
        public var from: String?

        public init(app: String, title: String? = nil, display: String, from: String? = nil) {
            self.app = app
            self.title = title
            self.display = display
            self.from = from
        }
    }

    /// Pairs each window a layout had with one it will have: same app and
    /// title first, then the app's windows in order, like `apply` does.
    /// Moved means another display, or more than a couple of points away.
    public static func changes(from old: [LayoutWindow], to new: [LayoutWindow]) -> Changes {
        func sameApp(_ a: LayoutWindow, _ b: LayoutWindow) -> Bool { a.app.caseInsensitiveCompare(b.app) == .orderedSame }
        var pair: [Int: Int] = [:]
        var used = Set<Int>()
        for (i, o) in old.enumerated() {
            guard let t = o.title else { continue }
            if let j = new.indices.first(where: { !used.contains($0) && sameApp(o, new[$0]) && new[$0].title == t }) {
                pair[i] = j
                used.insert(j)
            }
        }
        for (i, o) in old.enumerated() where pair[i] == nil {
            if let j = new.indices.first(where: { !used.contains($0) && sameApp(o, new[$0]) }) {
                pair[i] = j
                used.insert(j)
            }
        }
        func change(_ w: LayoutWindow, from: String? = nil) -> Change {
            Change(app: w.appName ?? w.app, title: w.title, display: w.display, from: from)
        }
        var out = Changes(added: [], removed: [], moved: [], unchanged: 0)
        for (i, o) in old.enumerated() {
            guard let j = pair[i] else { out.removed.append(change(o)); continue }
            let n = new[j]
            let near = Rect(x: o.x, y: o.y, w: o.w, h: o.h).isClose(to: Rect(x: n.x, y: n.y, w: n.w, h: n.h))
            if n.display != o.display || !near {
                out.moved.append(change(n, from: n.display != o.display ? o.display : nil))
            } else {
                out.unchanged += 1
            }
        }
        for (j, n) in new.enumerated() where !used.contains(j) { out.added.append(change(n)) }
        return out
    }

    /// `layouts save`. With `new`, only makes a new layout (LAYOUT_EXISTS if
    /// the name is taken); with `update`, only replaces an existing layout's
    /// windows (UNKNOWN_LAYOUT if there's none). Neither: either. `dryRun`
    /// answers the same without writing anything.
    func layoutsSave(_ input: Input) throws -> Saved {
        guard system.hasAccessibility() else {
            throw PanelerError(.noAccessibility, "Paneler isn't allowed to see windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Paneler.")
        }
        let ref = try input.requireString("layout")
        let onlyNew = try input.bool("new") ?? false
        let onlyUpdate = try input.bool("update") ?? false
        let dryRun = try input.bool("dryRun") ?? false
        if onlyNew && onlyUpdate {
            throw PanelerError(.badInput, "Say --new or --update, not both.", hint: "`paneler layouts save Desk --update` replaces Desk's windows; `--new` makes a new layout.")
        }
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
            throw PanelerError(.noWindow, "There are no windows to save.", hint: "Open the apps you want in the layout, put them where you like, then save again.")
        }
        func save(_ config: inout PanelerConfig) throws -> Saved {
            let existing = try? self.layoutIndex(ref, in: config)
            if onlyNew, let i = existing {
                throw PanelerError(.layoutExists, "There's already a layout \"\(config.layouts[i].name)\".",
                                 hint: "Pick another name, or update it with `paneler layouts save \(config.layouts[i].id) --update`.")
            }
            if onlyUpdate, existing == nil {
                throw PanelerError(.unknownLayout, "There's no layout \"\(ref)\" to update.",
                                 hint: "Run `paneler layouts list`, or save a new one with `paneler layouts save \"\(ref)\" --new`.")
            }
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
            var changes: Changes?
            let i: Int
            if let existing {
                i = existing
                changes = Agent.changes(from: config.layouts[i].windows, to: windows)
                config.layouts[i].windows = windows
                config.layouts[i].screens = screens
            } else {
                let id = Validation.isSlug(ref) ? ref : Validation.slug(from: ref)
                guard config.layout(id) == nil else { throw PanelerError(.layoutExists, "There's already a layout \"\(id)\".") }
                let name = try input.string("name") ?? ref
                try Agent.requireFreeLayoutName(name, id: id, in: config)
                config.layouts.append(Layout(id: id, name: name, screens: screens, windows: windows))
                i = config.layouts.count - 1
            }
            if let s = try input.string("shortcut") {
                let shortcut = try Shortcut(s)
                try Agent.requireFree(shortcut, in: config, except: "layout:\(config.layouts[i].id)")
                config.layouts[i].shortcut = shortcut.description
            }
            if let auto = try input.bool("auto") { config.layouts[i].auto = auto ? true : nil }
            return Saved(layout: LayoutView(config.layouts[i]), created: existing == nil, namedDisplays: named,
                         skipped: skipped, changes: changes, dryRun: dryRun)
        }
        if dryRun {
            var copy = try store.load()
            return try save(&copy)
        }
        return try changing { try save(&$0) }
    }

    // MARK: - Apply

    public struct Applied: Encodable {
        var layout: String
        var moved: [Placed]
        /// Saved windows Paneler couldn't place, and why.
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

    public func apply(layout l: Layout, config: PanelerConfig, dryRun: Bool) throws -> Applied {
        guard system.hasAccessibility() else {
            throw PanelerError(.noAccessibility, "Paneler isn't allowed to move windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Paneler.")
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
            } catch let e as PanelerError {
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

    func layoutsRename(_ input: Input, _ config: inout PanelerConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        let name = try input.requireString("name")
        try Agent.requireFreeLayoutName(name, in: config, except: config.layouts[i].id)
        config.layouts[i].name = name
        return LayoutView(config.layouts[i])
    }

    func layoutsRemove(_ input: Input, _ config: inout PanelerConfig) throws -> Removed {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        return Removed(removed: config.layouts.remove(at: i).id)
    }

    func layoutsShortcutSet(_ input: Input, _ config: inout PanelerConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        let s = try Shortcut(try input.requireString("shortcut"))
        try Agent.requireFree(s, in: config, except: "layout:\(config.layouts[i].id)")
        config.layouts[i].shortcut = s.description
        return LayoutView(config.layouts[i])
    }

    func layoutsShortcutClear(_ input: Input, _ config: inout PanelerConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        config.layouts[i].shortcut = nil
        return LayoutView(config.layouts[i])
    }

    func layoutsAuto(_ input: Input, _ config: inout PanelerConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        guard let on = try input.bool("on") else { throw PanelerError(.badInput, "Say on or off.", hint: "`paneler layouts auto \(config.layouts[i].id) on`") }
        config.layouts[i].auto = on ? true : nil
        return LayoutView(config.layouts[i])
    }

    /// Removes one app's windows from a layout.
    func layoutsForgetApp(_ input: Input, _ config: inout PanelerConfig) throws -> LayoutView {
        let i = try layoutIndex(try input.requireString("layout"), in: config)
        let app = try input.requireString("app")
        let before = config.layouts[i].windows.count
        config.layouts[i].windows.removeAll {
            $0.app.caseInsensitiveCompare(app) == .orderedSame || ($0.appName ?? "").caseInsensitiveCompare(app) == .orderedSame
        }
        guard config.layouts[i].windows.count < before else {
            throw PanelerError(.badInput, "\(config.layouts[i].name) has no \(app) windows.", hint: "Run `paneler layouts show \(config.layouts[i].id)`.")
        }
        return LayoutView(config.layouts[i])
    }
}
