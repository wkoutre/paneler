import Foundation

/// What only the running app can answer or do. The CLI's commands reach the
/// app over its socket; tests use the default (nothing registered).
public protocol AgentHost: Sendable {
    var version: String { get }
    /// Spot id → why its shortcut isn't registered (another app holds it, …).
    func shortcutProblems() -> [String: String]
    /// Shows where a spot would put a window, for a moment.
    func preview(_ placement: Placement) throws
    /// perch.json changed through a command: re-register shortcuts now.
    func configChanged()
    /// Whether Perch opens at login; turns it on or off first when `set` is given.
    func openAtLogin(_ set: Bool?) throws -> Bool
    /// Links the perch command inside the app into ~/.local/bin. `shellPath`
    /// is the caller's PATH (the CLI sends its own), to say whether that
    /// folder is on it; the app's own PATH says nothing about your shell's.
    func installCommand(shellPath: String?) throws -> InstalledCommand
    /// Where ~/.local/bin/perch points, for `doctor`; nil when this copy of
    /// Perch has no command to link (a development build, or no app).
    func commandLink(shellPath: String?) -> CommandLink?
}

extension AgentHost {
    public func commandLink(shellPath: String?) -> CommandLink? { nil }
}

public struct InstalledCommand: Encodable, Sendable {
    public var path: String
    public var target: String
    /// ~/.local/bin is on the caller's PATH; nil when the caller didn't say.
    public var onPath: Bool?
    public init(path: String, target: String, onPath: Bool?) {
        self.path = path
        self.target = target
        self.onPath = onPath
    }
}

public struct NoHost: AgentHost {
    public init() {}
    public var version: String { "dev" }
    public func shortcutProblems() -> [String: String] { [:] }
    public func preview(_ placement: Placement) throws {
        throw PerchError(.notAvailable, "Preview needs the Perch app running.")
    }
    public func configChanged() {}
    public func openAtLogin(_ set: Bool?) throws -> Bool {
        throw PerchError(.notAvailable, "Open at login needs the Perch app running.", hint: "Open Perch.app, then run `perch login set on`.")
    }
    public func installCommand(shellPath: String?) throws -> InstalledCommand {
        throw PerchError(.notAvailable, "Installing the command needs the Perch app running.", hint: "Open Perch.app, then run `perch command install`.")
    }
}

/// The JSON every command answers with, on the socket and on stdout.
public enum Envelope {
    public static let version = 1

    public static func success(_ data: any Encodable) -> Data {
        encode(OK(data: AnyEncodable(data)))
    }

    public static func failure(_ error: PerchError) -> Data {
        encode(Failed(error: .init(code: error.code.rawValue, message: error.message, hint: error.hint)))
    }

    struct OK: Encodable { var version = Envelope.version; var ok = true; var data: AnyEncodable }
    struct Failed: Encodable {
        var version = Envelope.version
        var ok = false
        var error: Detail
        struct Detail: Encodable { var code: String; var message: String; var hint: String? }
    }

    static func encode<T: Encodable>(_ v: T) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(v)) ?? Data(#"{"version":1,"ok":false,"error":{"code":"IO_FAILED","message":"Couldn't encode the answer."}}"#.utf8)
    }
}

struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ value: any Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

/// Every Perch command, GUI and CLI alike. The app runs commands here; the CLI
/// sends them to the app. Names are the CLI's words joined by dots.
public final class Agent: @unchecked Sendable {
    public let system: WindowSystem
    public let host: AgentHost
    public private(set) var locations: Locations

    public init(system: WindowSystem, locations: Locations, host: AgentHost = NoHost()) {
        self.system = system
        self.locations = locations
        self.host = host
    }

    /// One store per settings folder, so its lock orders every edit to that
    /// perch.json. Replaced only when the settings folder changes.
    public var store: ConfigStore {
        storeLock.lock()
        defer { storeLock.unlock() }
        if cachedStore?.folder != locations.settings { cachedStore = ConfigStore(folder: locations.settings) }
        return cachedStore!
    }
    private var cachedStore: ConfigStore?
    private let storeLock = NSLock()

    public static let commands: [String] = [
        "status", "doctor", "displays.list", "displays.name", "displays.forget",
        "windows.list", "windows.focused",
        "spots.list", "spots.show", "spots.add", "spots.rename", "spots.remove", "spots.set",
        "spots.shortcut.set", "spots.shortcut.clear", "spots.frame.set", "spots.frame.remove", "spots.capture",
        "snap", "move", "preview", "shortcuts.check",
        "config.path", "config.check", "config.show",
        "sync.status", "sync.folder.set", "sync.folder.reset",
        "login.status", "login.set", "command.install",
        "import.btt",
    ]

    /// Runs a command and returns the envelope as JSON bytes. Never throws.
    public func handle(_ command: String, _ input: Input) -> Data {
        do {
            return Envelope.success(try run(command, input))
        } catch let e as PerchError {
            return Envelope.failure(e)
        } catch {
            return Envelope.failure(PerchError(.ioFailed, "\(error)"))
        }
    }

    public func run(_ command: String, _ input: Input) throws -> any Encodable {
        switch command {
        case "status": return try status()
        case "doctor": return try doctor(input)
        case "displays.list": return try displaysList()
        case "displays.name": return try displaysName(input)
        case "displays.forget": return try displaysForget(input)
        case "windows.list": return try system.windows(app: try input.string("app"))
        case "windows.focused": return try system.focusedWindow()
        case "spots.list": return try store.load().spots.map(SpotView.init)
        case "spots.show": return SpotView(try spot(try input.requireString("spot"), in: store.load()))
        case "spots.add": return try changing { try spotsAdd(input, &$0) }
        case "spots.rename": return try changing { try spotsRename(input, &$0) }
        case "spots.remove": return try changing { try spotsRemove(input, &$0) }
        case "spots.set": return try changing { try spotsSet(input, &$0) }
        case "spots.shortcut.set": return try changing { try shortcutSet(input, &$0) }
        case "spots.shortcut.clear": return try changing { try shortcutClear(input, &$0) }
        case "spots.frame.set": return try changing { try frameSet(input, &$0) }
        case "spots.frame.remove": return try changing { try frameRemove(input, &$0) }
        case "spots.capture": return try capture(input)
        case "snap": return try snap(input)
        case "move": return try move(input)
        case "preview": return try preview(input)
        case "shortcuts.check": return try shortcutsCheck()
        case "config.path": return ["file": locations.configFile.path, "folder": locations.settings.path, "local": locations.local.path]
        case "config.check": return try configCheck(input)
        case "config.show": return try store.load()
        case "sync.status": return syncStatus()
        case "sync.folder.set": return try syncFolderSet(input)
        case "sync.folder.reset": return try syncFolderReset()
        case "login.status": return Login(openAtLogin: try host.openAtLogin(nil))
        case "login.set":
            guard let on = try input.bool("on") else { throw PerchError(.badInput, "on is required (true or false).") }
            return Login(openAtLogin: try host.openAtLogin(on))
        case "import.btt": return try importBTT(input)
        case "command.install": return try host.installCommand(shellPath: try input.string("path"))
        default:
            throw PerchError(.unknownCommand, "There's no command \"\(command)\".", hint: "Run `perch --help`.")
        }
    }

    // MARK: - Status

    public struct Status: Encodable {
        var version: String
        var accessibility: Bool
        var settingsFolder: String
        var configFile: String
        var spots: Int
        var displays: [DisplayView]
        var problems: [ValidationIssue]
        var shortcutProblems: [String: String]
        var conflicts: [String]
    }

    func status() throws -> Status {
        let config = try store.load()
        return Status(
            version: host.version,
            accessibility: system.hasAccessibility(),
            settingsFolder: locations.settings.path,
            configFile: locations.configFile.path,
            spots: config.spots.count,
            displays: try displayViews(config),
            problems: Validation.check(config),
            shortcutProblems: host.shortcutProblems(),
            conflicts: store.conflictCopies()
        )
    }

    // MARK: - Displays

    public struct DisplayView: Encodable {
        var id: UInt32?
        var key: String?
        var title: String?
        var connected: Bool
        var name: String?
        var main: Bool?
        var builtin: Bool?
        var size: String?
        var pixels: String?
        var scale: Double?
        var frame: Rect?
        var visibleFrame: Rect?
        var uuid: String?
        var vendor: UInt32?
        var model: UInt32?
        var serial: UInt32?
    }

    func displayViews(_ config: PerchConfig) throws -> [DisplayView] {
        let displays = try system.displays()
        let names = DisplayMatcher.assign(config.displays, to: displays)
        var views = arrangementOrder(displays).map { d in
            DisplayView(id: d.id, key: names[d.id], title: names[d.id].flatMap { config.displays[$0]?.title },
                        connected: true, name: d.displayName, main: d.main, builtin: d.builtin, size: d.size,
                        pixels: "\(d.pixelWidth)x\(d.pixelHeight)", scale: d.scale, frame: d.frame,
                        visibleFrame: d.visibleFrame, uuid: d.uuid, vendor: d.vendor, model: d.model, serial: d.serial)
        }
        let connectedKeys = Set(names.values)
        for key in config.displays.keys.sorted() where !connectedKeys.contains(key) {
            let e = config.displays[key]!
            views.append(DisplayView(key: key, title: e.title, connected: false, size: e.lastSize,
                                     uuid: e.match.uuid, vendor: e.match.vendor, model: e.match.model, serial: e.match.serial))
        }
        return views
    }

    func displaysList() throws -> [DisplayView] { try displayViews(try store.load()) }

    /// A connected display by id, "main", "builtin", or its key.
    func connectedDisplay(_ ref: String, _ config: PerchConfig, _ displays: [DisplayInfo]) throws -> DisplayInfo {
        if let id = UInt32(ref), let d = displays.first(where: { $0.id == id }) { return d }
        if ref == "main", let d = displays.first(where: \.main) { return d }
        if ref == "builtin", let d = displays.first(where: \.builtin) { return d }
        if let d = DisplayMatcher.display(for: ref, entries: config.displays, displays: displays) { return d }
        if config.displays[ref] != nil {
            throw PerchError(.displayNotConnected, "\(ref) isn't connected.")
        }
        throw PerchError(.unknownDisplay, "No connected display is \"\(ref)\".",
                         hint: "Use an id, key, main or builtin from `perch displays list`.")
    }

    /// The key of a display named by key, id, "main" or "builtin", for
    /// commands that look frames up by key.
    func displayKey(_ ref: String?, _ config: PerchConfig, _ displays: [DisplayInfo]) throws -> String? {
        guard let ref, !ref.isEmpty else { return nil }
        if config.displays[ref] != nil { return ref }
        let d = try connectedDisplay(ref, config, displays)
        guard let key = DisplayMatcher.assign(config.displays, to: displays)[d.id] else {
            throw PerchError(.noFrameForDisplay, "Display \(d.id) has no key yet, so no spot has a frame for it.",
                             hint: "perch displays name \(d.id) --as <key>")
        }
        return key
    }

    public struct Named: Encodable { var key: String; var renamedFrom: String?; var display: DisplayView? }

    func displaysName(_ input: Input) throws -> Named {
        let ref = try input.requireString("display")
        let key = try input.requireString("as")
        guard Validation.isSlug(key) else {
            throw PerchError(.badInput, "\"\(key)\" can't be a display key.", hint: "Use lowercase letters, digits and dashes, e.g. studio.")
        }
        let title = try input.string("title")
        let displays = try system.displays()
        var renamedFrom: String?
        try changing { config in
            let d = try self.connectedDisplay(ref, config, displays)
            let current = DisplayMatcher.assign(config.displays, to: displays)[d.id]
            if let old = current, old != key {
                if config.displays[key] != nil {
                    throw PerchError(.badInput, "\"\(key)\" already names another display.",
                                     hint: "Forget it first with `perch displays forget \(key)`, or pick another key.")
                }
                Agent.renameDisplay(old, to: key, in: &config)
                renamedFrom = old
            }
            var entry = config.displays[key] ?? DisplayEntry(match: DisplayMatch())
            entry.match = DisplayMatcher.fingerprint(of: d, among: displays)
            entry.lastSize = d.size
            if let title { entry.title = title.isEmpty ? nil : title }
            else if entry.title == nil { entry.title = d.name.isEmpty ? nil : d.name }
            config.displays[key] = entry
        }
        let view = try displayViews(try store.load()).first { $0.key == key }
        return Named(key: key, renamedFrom: renamedFrom, display: view)
    }

    static func renameDisplay(_ old: String, to new: String, in config: inout PerchConfig) {
        config.displays[new] = config.displays.removeValue(forKey: old)
        for i in config.spots.indices {
            if config.spots[i].display == old { config.spots[i].display = new }
            for j in config.spots[i].frames.indices where config.spots[i].frames[j].display == old {
                config.spots[i].frames[j].display = new
            }
        }
    }

    public struct Forgot: Encodable { var key: String; var removedFrames: Int }

    func displaysForget(_ input: Input) throws -> Forgot {
        let key = try input.requireString("display")
        let force = try input.bool("force") ?? false
        let removed: Int = try changing { config in
            guard config.displays[key] != nil else { throw PerchError(.unknownDisplay, "No display is named \"\(key)\".") }
            let uses = config.spots.reduce(0) { $0 + $1.frames.filter { $0.display == key }.count }
            let pins = config.spots.filter { $0.display == key }.map(\.id)
            if (uses > 0 || !pins.isEmpty) && !force {
                throw PerchError(.badInput, "\(uses) frame(s) and \(pins.count) pinned spot(s) use \(key).",
                                 hint: "Add --force to remove those frames and unpin those spots too.")
            }
            config.displays[key] = nil
            for i in config.spots.indices {
                config.spots[i].frames.removeAll { $0.display == key }
                if config.spots[i].display == key { config.spots[i].display = nil }
            }
            return uses
        }
        return Forgot(key: key, removedFrames: removed)
    }

    /// A key for a display that has none yet: "laptop" for a built-in screen,
    /// else from its name, unique among `config.displays`.
    static func suggestedKey(for d: DisplayInfo, in config: PerchConfig) -> String {
        let base = d.builtin ? "laptop" : Validation.slug(from: d.name.isEmpty ? "display" : d.name)
        var key = base == "spot" ? "display" : base
        var n = 2
        while config.displays[key] != nil {
            key = "\(base)-\(n)"
            n += 1
        }
        return key
    }

    // MARK: - Spots

    public struct SpotView: Encodable {
        var id: String
        var name: String
        var shortcut: String?
        var keys: String?
        var display: String?
        var fallback: String?
        var frames: [FrameSpec]
        init(_ s: Spot) {
            id = s.id
            name = s.name
            shortcut = s.shortcut
            keys = s.shortcut.flatMap { try? Shortcut($0) }?.symbols
            display = s.display
            fallback = s.fallback?.rawValue
            frames = s.frames
        }
    }

    func spot(_ ref: String, in config: PerchConfig) throws -> Spot {
        if let s = config.spot(ref) { return s }
        if let s = config.spots.first(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) { return s }
        throw PerchError(.unknownSpot, "There's no spot \"\(ref)\".", hint: "Run `perch spots list`.")
    }

    func spotIndex(_ ref: String, in config: PerchConfig) throws -> Int {
        let s = try spot(ref, in: config)
        return config.spotIndex(s.id)!
    }

    /// Applies an edit to perch.json, then tells the app.
    @discardableResult
    func changing<T>(_ edit: (inout PerchConfig) throws -> T) throws -> T {
        let result = try store.update(edit)
        host.configChanged()
        return result
    }

    func spotsAdd(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let name = try input.requireString("name")
        let id = try input.string("id") ?? Validation.slug(from: name)
        guard Validation.isSlug(id) else { throw PerchError(.badInput, "\"\(id)\" can't be a spot id.", hint: "Use lowercase letters, digits and dashes.") }
        guard config.spot(id) == nil else {
            throw PerchError(.spotExists, "There's already a spot \"\(id)\".", hint: "Pick another --id.")
        }
        var spot = Spot(id: id, name: name)
        if let s = try input.string("shortcut") { spot.shortcut = try Shortcut(s).description }
        if let d = try input.string("display"), !d.isEmpty { spot.display = d }
        spot.fallback = try input.enumValue("fallback", Fallback.self)
        config.spots.append(spot)
        return SpotView(spot)
    }

    func spotsRename(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        config.spots[i].name = try input.requireString("name")
        return SpotView(config.spots[i])
    }

    public struct Removed: Encodable { var removed: String }

    func spotsRemove(_ input: Input, _ config: inout PerchConfig) throws -> Removed {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        return Removed(removed: config.spots.remove(at: i).id)
    }

    func spotsSet(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        if input.has("display") {
            let d = try input.string("display") ?? ""
            config.spots[i].display = (d.isEmpty || d == "none") ? nil : d
        }
        if input.has("fallback") { config.spots[i].fallback = try input.enumValue("fallback", Fallback.self) }
        return SpotView(config.spots[i])
    }

    func shortcutSet(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        let s = try Shortcut(try input.requireString("shortcut"))
        if let other = config.spots.first(where: { $0.id != config.spots[i].id && $0.shortcut.flatMap { try? Shortcut($0) } == s }) {
            throw PerchError(.shortcutTaken, "\(s) is already the shortcut for \(other.name).",
                             hint: "Clear it there first with `perch spots shortcut clear \(other.id)`.")
        }
        config.spots[i].shortcut = s.description
        return SpotView(config.spots[i])
    }

    func shortcutClear(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        config.spots[i].shortcut = nil
        return SpotView(config.spots[i])
    }

    func frameSpec(_ input: Input, display: String) throws -> FrameSpec {
        let size = try input.string("size")
        if let size, DisplaySize(size) == nil { throw PerchError(.badInput, "\"\(size)\" isn't a size like 2560x1440.") }
        return FrameSpec(
            display: display, size: size.flatMap(DisplaySize.init)?.description,
            x: try input.requireDouble("x"), y: try input.requireDouble("y"),
            w: try input.requireDouble("w"), h: try input.requireDouble("h"),
            area: try input.enumValue("area", Area.self), anchor: try input.enumValue("anchor", Anchor.self)
        )
    }

    /// Puts `spec` in the spot: replaces the frame for the same display and
    /// resolution, or adds one (`append` adds another to cycle through).
    static func place(_ spec: FrameSpec, in spot: inout Spot, append: Bool) -> Int {
        if !append, let j = spot.frames.firstIndex(where: { $0.sameSlot(as: spec) }) {
            spot.frames[j] = spec
            return j
        }
        spot.frames.append(spec)
        return spot.frames.count - 1
    }

    func frameSet(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        let display = try input.requireString("display")
        guard config.displays[display] != nil else {
            throw PerchError(.unknownDisplay, "No display is named \"\(display)\".", hint: "Name it with `perch displays name`.")
        }
        let spec = try frameSpec(input, display: display)
        if let index = try input.int("index") {
            guard config.spots[i].frames.indices.contains(index) else {
                throw PerchError(.badInput, "\(config.spots[i].name) has no frame \(index).")
            }
            config.spots[i].frames[index] = spec
        } else {
            _ = Agent.place(spec, in: &config.spots[i], append: try input.bool("append") ?? false)
        }
        return SpotView(config.spots[i])
    }

    func frameRemove(_ input: Input, _ config: inout PerchConfig) throws -> SpotView {
        let i = try spotIndex(try input.requireString("spot"), in: config)
        if let index = try input.int("index") {
            guard config.spots[i].frames.indices.contains(index) else {
                throw PerchError(.badInput, "\(config.spots[i].name) has no frame \(index).")
            }
            config.spots[i].frames.remove(at: index)
            return SpotView(config.spots[i])
        }
        let display = try input.requireString("display")
        let size = try input.string("size").flatMap(DisplaySize.init)?.description
        let before = config.spots[i].frames.count
        config.spots[i].frames.removeAll { $0.display == display && $0.size == size }
        if config.spots[i].frames.count == before {
            throw PerchError(.badInput, "\(config.spots[i].name) has no frame for \(display)\(size.map { " at \($0)" } ?? "").")
        }
        return SpotView(config.spots[i])
    }

    public struct Captured: Encodable {
        var spot: SpotView
        var created: Bool
        var display: String
        var namedDisplay: Bool
        var frame: FrameSpec
        var window: WindowInfo
    }

    /// Saves the window's current frame as the spot's frame for its display.
    /// Creates the spot (with `name`) and names the display when needed.
    func capture(_ input: Input) throws -> Captured {
        let window = try targetWindow(input)
        let displays = try system.displays()
        guard let d = displayFor(window: window.frame, in: displays) else { throw PerchError(.noDisplay, "macOS reports no displays.") }
        let ref = try input.requireString("spot")
        let perResolution = try input.bool("thisResolution") ?? false
        let area = try input.enumValue("area", Area.self)
        let append = try input.bool("append") ?? false
        let onlyNew = try input.bool("new") ?? false
        var result: Captured?
        try changing { config in
            var namedDisplay = false
            var key = DisplayMatcher.assign(config.displays, to: displays)[d.id]
            if key == nil {
                let k = Agent.suggestedKey(for: d, in: config)
                config.displays[k] = DisplayEntry(title: d.name.isEmpty ? nil : d.name,
                                                  match: DisplayMatcher.fingerprint(of: d, among: displays), lastSize: d.size)
                key = k
                namedDisplay = true
            }
            config.displays[key!]?.lastSize = d.size
            var created = false
            let i: Int
            if let existing = try? self.spotIndex(ref, in: config) {
                if onlyNew {
                    throw PerchError(.spotExists, "There's already a spot \"\(config.spots[existing].name)\".",
                                     hint: "Pick another name, or save into that spot.")
                }
                i = existing
            } else {
                let name = try input.string("name") ?? ref
                let id = Validation.isSlug(ref) ? ref : Validation.slug(from: ref)
                guard config.spot(id) == nil else { throw PerchError(.spotExists, "There's already a spot \"\(id)\".") }
                config.spots.append(Spot(id: id, name: name))
                i = config.spots.count - 1
                created = true
            }
            let measuredIn = (area ?? .full) == .full ? d.frame : d.visibleFrame
            let r = window.frame.relative(to: measuredIn).rounded
            let spec = FrameSpec(display: key!, size: perResolution ? d.size : nil, x: r.x, y: r.y, w: r.w, h: r.h, area: area)
            _ = Agent.place(spec, in: &config.spots[i], append: append)
            result = Captured(spot: SpotView(config.spots[i]), created: created, display: key!,
                              namedDisplay: namedDisplay, frame: spec, window: window)
        }
        return result!
    }

    // MARK: - Snapping

    public struct Moved: Encodable {
        var window: WindowInfo
        var placement: Placement?
        var requested: Rect
        var actual: Rect?
        /// The app kept a different size or place (minimum sizes, terminal grids).
        var clamped: Bool
        var dryRun: Bool
    }

    /// The window a command acts on: `window` (id), else the first window of
    /// `app` (name or bundle id), else the focused window.
    func targetWindow(_ input: Input) throws -> WindowInfo {
        guard system.hasAccessibility() else {
            throw PerchError(.noAccessibility, "Perch isn't allowed to move windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Perch.")
        }
        if let id = try input.int("window") {
            guard let id = UInt32(exactly: id) else {
                throw PerchError(.badInput, "window must be a window id from `perch windows list`.")
            }
            return try system.window(id: id)
        }
        if let app = try input.string("app"), !app.isEmpty {
            let all = try system.windows(app: app).filter { !$0.minimized }
            guard let w = all.first else { throw PerchError(.noWindow, "\(app) has no open window.") }
            return w
        }
        return try system.focusedWindow()
    }

    func apply(_ target: Rect, to window: WindowInfo, placement: Placement?, dryRun: Bool) throws -> Moved {
        if window.fullscreen {
            throw PerchError(.windowFullscreen, "That window is full screen.", hint: "Leave full screen first (⌃⌘F).")
        }
        if window.minimized { throw PerchError(.windowMinimized, "That window is minimized.") }
        let requested = target.rounded
        if dryRun { return Moved(window: window, placement: placement, requested: requested, actual: nil, clamped: false, dryRun: true) }
        let actual = try system.setFrame(requested, of: window)
        return Moved(window: window, placement: placement, requested: requested, actual: actual,
                     clamped: !actual.isClose(to: requested, tolerance: 1), dryRun: false)
    }

    func snap(_ input: Input) throws -> Moved {
        let config = try store.load()
        let s = try spot(try input.requireString("spot"), in: config)
        let window = try targetWindow(input)
        let displays = try system.displays()
        let placement = try SpotResolver.resolve(spot: s, config: config, window: window, displays: displays,
                                                 displayOverride: try displayKey(try input.string("display"), config, displays))
        return try apply(placement.target, to: window, placement: placement, dryRun: try input.bool("dryRun") ?? false)
    }

    /// Snaps by spot id, for the app's shortcuts.
    public func snap(spot id: String) throws -> Moved {
        try snap(Input(["spot": .string(id)]))
    }

    func move(_ input: Input) throws -> Moved {
        let window = try targetWindow(input)
        let config = try store.load()
        let displays = try system.displays()
        let d: DisplayInfo
        if let ref = try input.string("display") {
            d = try connectedDisplay(ref, config, displays)
        } else {
            guard let here = displayFor(window: window.frame, in: displays) else { throw PerchError(.noDisplay, "macOS reports no displays.") }
            d = here
        }
        let spec = try frameSpec(input, display: "")
        let area = spec.effectiveArea == .full ? d.frame : d.visibleFrame
        return try apply(spec.absolute(in: area), to: window, placement: nil, dryRun: try input.bool("dryRun") ?? false)
    }

    func preview(_ input: Input) throws -> Placement {
        let config = try store.load()
        let s = try spot(try input.requireString("spot"), in: config)
        let displays = try system.displays()
        let window: WindowInfo
        if let ref = try input.string("display") {
            let d = try connectedDisplay(ref, config, displays)
            window = WindowInfo(id: 0, app: "", frame: Rect(x: d.frame.midX, y: d.frame.midY, w: 1, h: 1))
            let placement = try SpotResolver.resolve(spot: s, config: config, window: window, displays: displays,
                                                     displayOverride: DisplayMatcher.assign(config.displays, to: displays)[d.id])
            try host.preview(placement)
            return placement
        }
        window = try targetWindow(input)
        let placement = try SpotResolver.resolve(spot: s, config: config, window: window, displays: displays)
        try host.preview(placement)
        return placement
    }

    // MARK: - Shortcuts, config, sync

    public struct ShortcutCheck: Encodable { var spot: String; var shortcut: String?; var keys: String?; var problems: [String] }

    func shortcutsCheck() throws -> [ShortcutCheck] {
        let config = try store.load()
        let issues = Validation.check(config)
        let registered = host.shortcutProblems()
        return config.spots.map { s in
            var problems = issues.filter { $0.path == "spots[\(s.id)].shortcut" }.map(\.message)
            if let r = registered[s.id] { problems.append(r) }
            return ShortcutCheck(spot: s.id, shortcut: s.shortcut, keys: s.shortcut.flatMap { try? Shortcut($0) }?.symbols, problems: problems)
        }
    }

    public struct Checked: Encodable { var file: String; var ok: Bool; var problems: [ValidationIssue] }

    func configCheck(_ input: Input) throws -> Checked {
        let url = try input.string("file").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? locations.configFile
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            if url == locations.configFile, !FileManager.default.fileExists(atPath: url.path) {
                return Checked(file: url.path, ok: true, problems: [])
            }
            throw PerchError(.ioFailed, "Couldn't read \(url.path).")
        }
        do {
            let config = try ConfigStore.decode(data)
            let problems = Validation.check(config)
            return Checked(file: url.path, ok: !problems.contains { $0.severity == .error }, problems: problems)
        } catch let e as PerchError {
            return Checked(file: url.path, ok: false, problems: [ValidationIssue(.error, "", e.message)])
        }
    }

    public struct Login: Encodable { var openAtLogin: Bool }

    public struct SyncStatus: Encodable { var settingsFolder: String; var local: Bool; var conflicts: [String] }

    func syncStatus() -> SyncStatus {
        SyncStatus(settingsFolder: locations.settings.path, local: locations.settings == locations.local,
                   conflicts: store.conflictCopies())
    }

    public struct FolderChanged: Encodable { var settingsFolder: String; var copied: Bool; var adopted: Bool }

    /// Moves perch.json to `path`. If that folder already has one (another Mac
    /// put it there), this Mac adopts it; otherwise this Mac's file is copied in.
    func syncFolderSet(_ input: Input) throws -> FolderChanged {
        let path = (try input.requireString("path") as NSString).expandingTildeInPath
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw PerchError(.badInput, "\(folder.path) isn't a folder.", hint: "Create it first, e.g. inside your iCloud Drive or Dropbox.")
        }
        let target = ConfigStore(folder: folder)
        let adopted = FileManager.default.fileExists(atPath: target.file.path)
        var copied = false
        if adopted {
            _ = try target.load()
        } else {
            try target.save(try store.load())
            copied = true
        }
        let local = LocalState(settingsFolder: folder.path)
        try local.save(to: locations.local)
        locations = Locations(local: locations.local, settings: folder)
        host.configChanged()
        return FolderChanged(settingsFolder: folder.path, copied: copied, adopted: adopted)
    }

    func syncFolderReset() throws -> FolderChanged {
        let old = store
        let config = try old.load()
        locations = Locations(local: locations.local, settings: locations.local)
        let target = store
        let copied = !FileManager.default.fileExists(atPath: target.file.path)
        if copied { try target.save(config) }
        try LocalState().save(to: locations.local)
        host.configChanged()
        return FolderChanged(settingsFolder: locations.local.path, copied: copied, adopted: !copied)
    }
}
