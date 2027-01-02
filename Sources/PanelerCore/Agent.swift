import Foundation

/// What only the running app can answer or do. The CLI's commands reach the
/// app over its socket; tests use the default (nothing registered).
public protocol AgentHost: Sendable {
    var version: String { get }
    /// Position id → why its shortcut isn't registered (another app holds it, …).
    func shortcutProblems() -> [String: String]
    /// Shows where a position would put a window, for a moment.
    func preview(_ placement: Placement) throws
    /// paneler.json changed through a command: re-register shortcuts now.
    func configChanged()
    /// Whether Paneler opens at login; turns it on or off first when `set` is given.
    func openAtLogin(_ set: Bool?) throws -> Bool
    /// Whether launchd reopens Paneler if it quits unexpectedly (`KeepAlive`);
    /// nil when only the app can tell.
    func keepAlive() -> KeepAliveState?
    /// Links the paneler command inside the app into ~/.local/bin. `shellPath`
    /// is the caller's PATH (the CLI sends its own), to say whether that
    /// folder is on it; the app's own PATH says nothing about your shell's.
    func installCommand(shellPath: String?) throws -> InstalledCommand
    /// Where ~/.local/bin/paneler points, for `doctor`; nil when this copy of
    /// Paneler has no command to link (a development build, or no app).
    func commandLink(shellPath: String?) -> CommandLink?
    /// How Paneler updates itself; changes the settings first when `change` is given.
    func updateSettings(_ change: UpdateChange?) throws -> UpdateState
    /// Checks for an update now, or installs the downloaded one and restarts.
    func updateNow(_ action: UpdateAction) throws -> UpdateState
    /// macOS's own edge tiling settings; nil when only the app can read them.
    func systemTiling() -> SystemTiling?
    /// Opens the tour window on what `paneler tour show` asked for.
    func showTour(_ request: TourRequest) throws
    /// A command changed what the tour has seen: the app reads it again.
    func tourChanged()
    /// This Mac finished the welcome Paneler had before the tour (0.1.15 and
    /// older), so the tour starts from what that welcome showed.
    var welcomedBeforeTour: Bool { get }
    /// Shows keyboard hints over the controls in scope, as the shortcut does.
    func showHints(_ request: HintsRequest) throws
    /// macOS's Reduce Motion setting; nil when only the app can read it.
    func reduceMotion() -> Bool?
    /// The changelog built into the app; nil when it was built without one.
    var changelog: Changelog? { get }
    /// The skill bundled in the app, for the person's home folder (or the test
    /// home); nil when the app was built without it.
    var agentSkill: AgentSkill.Installer? { get }
    /// `paneler text-size set` saved another size: the app draws at it at once.
    func textSizeChanged(_ size: TextSize)
    /// `paneler agent-skill install|remove` changed agents' skill folders.
    func agentSkillChanged()
}

extension AgentHost {
    public func systemTiling() -> SystemTiling? { nil }
    public func keepAlive() -> KeepAliveState? { nil }
    public func showTour(_ request: TourRequest) throws {
        throw PanelerError(.notAvailable, "The tour needs the Paneler app running.", hint: "Open Paneler.app, then run `paneler tour show`.")
    }
    public func tourChanged() {}
    public func showHints(_ request: HintsRequest) throws {
        throw PanelerError(.notAvailable, "Keyboard hints need the Paneler app running.", hint: "Open Paneler.app, then run `paneler ui hints`.")
    }
    public var welcomedBeforeTour: Bool { false }
    public func reduceMotion() -> Bool? { nil }
    public var changelog: Changelog? { nil }
    public var agentSkill: AgentSkill.Installer? { nil }
    public func textSizeChanged(_ size: TextSize) {}
    public func agentSkillChanged() {}
    public func commandLink(shellPath: String?) -> CommandLink? { nil }
    public func updateSettings(_ change: UpdateChange?) throws -> UpdateState {
        throw PanelerError(.notAvailable, "Updates need the Paneler app running.", hint: "Open Paneler.app, then run `paneler updates status`.")
    }
    public func updateNow(_ action: UpdateAction) throws -> UpdateState {
        throw PanelerError(.notAvailable, "Updates need the Paneler app running.", hint: "Open Paneler.app, then run `paneler updates status`.")
    }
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
        throw PanelerError(.notAvailable, "Preview needs the Paneler app running.")
    }
    public func configChanged() {}
    public func openAtLogin(_ set: Bool?) throws -> Bool {
        throw PanelerError(.notAvailable, "Open at login needs the Paneler app running.", hint: "Open Paneler.app, then run `paneler login set on`.")
    }
    public func installCommand(shellPath: String?) throws -> InstalledCommand {
        throw PanelerError(.notAvailable, "Installing the command needs the Paneler app running.", hint: "Open Paneler.app, then run `paneler command install`.")
    }
}

/// The JSON every command answers with, on the socket and on stdout.
public enum Envelope {
    public static let version = 1

    public static func success(_ data: any Encodable) -> Data {
        encode(OK(data: AnyEncodable(data)))
    }

    public static func failure(_ error: PanelerError) -> Data {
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

/// Every Paneler command, GUI and CLI alike. The app runs commands here; the CLI
/// sends them to the app. Names are the CLI's words joined by dots.
public final class Agent: @unchecked Sendable {
    public let system: WindowSystem
    public let host: AgentHost
    public private(set) var locations: Locations
    /// What each window snapped by Paneler had before, for `windows.restore`.
    public let snaps = SnapMemory()

    public init(system: WindowSystem, locations: Locations, host: AgentHost = NoHost()) {
        self.system = system
        self.locations = locations
        self.host = host
    }

    /// One store per settings folder, so its lock orders every edit to that
    /// paneler.json. Replaced only when the settings folder changes.
    public var store: ConfigStore {
        storeLock.lock()
        defer { storeLock.unlock() }
        if cachedStore?.folder != locations.settings { 
            cachedStore = ConfigStore(folder: locations.settings, shared: locations.settings != locations.local)
        }
        return cachedStore!
    }
    private var cachedStore: ConfigStore?
    private let storeLock = NSLock()

    /// The last read of an app's controls and what it was asked for, so
    /// `ui press <id>` (and a picked hint) uses what was just listed.
    private var lastControls: (UISnapshot, UIScope)?
    private let controlsLock = NSLock()

    func rememberUI(_ snapshot: UISnapshot, _ scope: UIScope) {
        controlsLock.lock()
        defer { controlsLock.unlock() }
        lastControls = (snapshot, scope)
    }

    func lastUI() -> (UISnapshot, UIScope)? {
        controlsLock.lock()
        defer { controlsLock.unlock() }
        return lastControls
    }

    public static let commands: [String] = [
        "status", "doctor", "displays.list", "displays.name", "displays.forget",
        "windows.list", "windows.focused", "windows.restore",
        "positions.list", "positions.show", "positions.add", "positions.rename", "positions.remove", "positions.set",
        "positions.shortcut.set", "positions.shortcut.clear", "positions.frame.set", "positions.frame.remove", "positions.capture", "positions.presets.list", "positions.presets.add",
        "layouts.list", "layouts.show", "layouts.save", "layouts.apply", "layouts.rename", "layouts.remove",
        "layouts.shortcut.set", "layouts.shortcut.clear", "layouts.auto", "layouts.forget",
        "zones.status", "zones.set", "zones.edge.set", "zones.add", "zones.remove", "zones.hit", "zones.drop",
        "animation.status", "animation.set",
        "snap", "move", "preview", "shortcuts.check", "shortcuts.list", "shortcuts.set", "shortcuts.clear",
        "config.path", "config.check", "config.show",
        "sync.status", "sync.folder.set", "sync.folder.reset",
        "login.status", "login.set", "command.install",
        "updates.status", "updates.set", "updates.check", "updates.install",
        "import.btt", "support",
    ] + tourCommands + uiCommands + changelogCommands + skillCommands + folderCommands + textSizeCommands

    /// Runs a command and returns the envelope as JSON bytes. Never throws.
    public func handle(_ command: String, _ input: Input) -> Data {
        do {
            return Envelope.success(try run(command, input))
        } catch let e as PanelerError {
            return Envelope.failure(e)
        } catch {
            return Envelope.failure(PanelerError(.ioFailed, "\(error)"))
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
        case "windows.restore": return try windowsRestore(input)
        case "positions.list": return try store.load().positions.map(PositionView.init)
        case "positions.show": return PositionView(try position(try input.requireString("position"), in: store.load()))
        case "positions.add": return try changing { try positionsAdd(input, &$0) }
        case "positions.rename": return try changing { try positionsRename(input, &$0) }
        case "positions.remove": return try changing { try positionsRemove(input, &$0) }
        case "positions.set": return try changing { try positionsSet(input, &$0) }
        case "positions.shortcut.set": return try changing { try shortcutSet(input, &$0) }
        case "positions.shortcut.clear": return try changing { try shortcutClear(input, &$0) }
        case "positions.frame.set": return try changing { try frameSet(input, &$0) }
        case "positions.frame.remove": return try changing { try frameRemove(input, &$0) }
        case "positions.capture": return try capture(input)
        case "positions.presets.list": return try presetsList()
        case "positions.presets.add": return try changing { try presetsAdd(input, &$0) }
        case "layouts.list": return try store.load().layouts.map(LayoutView.init)
        case "layouts.show": return LayoutView(try layout(try input.requireString("layout"), in: store.load()))
        case "layouts.save": return try layoutsSave(input)
        case "layouts.apply": return try layoutsApply(input)
        case "layouts.rename": return try changing { try layoutsRename(input, &$0) }
        case "layouts.remove": return try changing { try layoutsRemove(input, &$0) }
        case "layouts.shortcut.set": return try changing { try layoutsShortcutSet(input, &$0) }
        case "layouts.shortcut.clear": return try changing { try layoutsShortcutClear(input, &$0) }
        case "layouts.auto": return try changing { try layoutsAuto(input, &$0) }
        case "layouts.forget": return try changing { try layoutsForgetApp(input, &$0) }
        case "zones.status": return try zonesStatus()
        case "zones.set": return try changing { try zonesSet(input, &$0) }
        case "zones.edge.set": return try changing { try zonesEdgeSet(input, &$0) }
        case "zones.add": return try changing { try zonesMark(input, &$0, on: true) }
        case "zones.remove": return try changing { try zonesMark(input, &$0, on: false) }
        case "zones.hit": return try zonesHit(input)
        case "zones.drop": return try zonesDrop(input)
        case "animation.status": return try animationStatus()
        case "animation.set": return try changing { try animationSet(input, &$0) }
        case "snap": return try snap(input)
        case "move": return try move(input)
        case "preview": return try preview(input)
        case "shortcuts.check": return try shortcutsCheck()
        case "shortcuts.list": return try actionsList()
        case "shortcuts.set": return try changing { try actionShortcutSet(input, &$0) }
        case "shortcuts.clear": return try changing { try actionShortcutClear(input, &$0) }
        case "config.path": return ["file": locations.configFile.path, "folder": locations.settings.path, "local": locations.local.path]
        case "config.check": return try configCheck(input)
        case "config.show": return try store.load()
        case "sync.status": return syncStatus()
        case "sync.folder.set": return try syncFolderSet(input)
        case "sync.folder.reset": return try syncFolderReset()
        case "login.status": return login(try host.openAtLogin(nil))
        case "login.set":
            guard let on = try input.bool("on") else { throw PanelerError(.badInput, "on is required (true or false).") }
            return login(try host.openAtLogin(on))
        case "updates.status": return try host.updateSettings(nil)
        case "updates.set": return try updatesSet(input)
        case "updates.check": return try host.updateNow(.check)
        case "updates.install": return try host.updateNow(.install)
        case "import.btt": return try importBTT(input)
        case "tour.status", "tour.show", "tour.done", "tour.reset": return try tour(command, input)
        case "ui.list", "ui.press", "ui.type", "ui.hints": return try uiCommand(command, input)
        case "folders.status", "folders.set", "folders.add", "folders.remove", "folders.forget", "folders.jump": return try folderCommand(command, input)
        case "text-size.get", "text-size.set": return try textSize(command, input)
        case "changelog.list": return try changelogList(input)
        case "agent-skill.status", "agent-skill.install", "agent-skill.remove": return try agentSkill(command, input)
        case "command.install": return try host.installCommand(shellPath: try input.string("path"))
        case "support": return Support.view
        default:
            throw PanelerError(.unknownCommand, "There's no command \"\(command)\".", hint: "Run `paneler --help`.")
        }
    }

    // MARK: - Status

    public struct Status: Encodable {
        var version: String
        var accessibility: Bool
        var settingsFolder: String
        var configFile: String
        var positions: Int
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
            positions: config.positions.count,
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

    func displayViews(_ config: PanelerConfig) throws -> [DisplayView] {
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
    func connectedDisplay(_ ref: String, _ config: PanelerConfig, _ displays: [DisplayInfo]) throws -> DisplayInfo {
        if let id = UInt32(ref), let d = displays.first(where: { $0.id == id }) { return d }
        if ref == "main", let d = displays.first(where: \.main) { return d }
        if ref == "builtin", let d = displays.first(where: \.builtin) { return d }
        if let d = DisplayMatcher.display(for: ref, entries: config.displays, displays: displays) { return d }
        if config.displays[ref] != nil {
            throw PanelerError(.displayNotConnected, "\(ref) isn't connected.")
        }
        throw PanelerError(.unknownDisplay, "No connected display is \"\(ref)\".",
                         hint: "Use an id, key, main or builtin from `paneler displays list`.")
    }

    /// The key of a display named by key, id, "main" or "builtin", for
    /// commands that look frames up by key.
    func displayKey(_ ref: String?, _ config: PanelerConfig, _ displays: [DisplayInfo]) throws -> String? {
        guard let ref, !ref.isEmpty else { return nil }
        if config.displays[ref] != nil { return ref }
        let d = try connectedDisplay(ref, config, displays)
        guard let key = DisplayMatcher.assign(config.displays, to: displays)[d.id] else {
            throw PanelerError(.noFrameForDisplay, "Display \(d.id) has no key yet, so no position has a frame for it.",
                             hint: "paneler displays name \(d.id) --as <key>")
        }
        return key
    }

    public struct Named: Encodable { var key: String; var renamedFrom: String?; var display: DisplayView? }

    func displaysName(_ input: Input) throws -> Named {
        let ref = try input.requireString("display")
        let key = try input.requireString("as")
        guard Validation.isSlug(key) else {
            throw PanelerError(.badInput, "\"\(key)\" can't be a display key.", hint: "Use lowercase letters, digits and dashes, e.g. studio.")
        }
        let title = try input.string("title")
        let displays = try system.displays()
        var renamedFrom: String?
        try changing { config in
            let d = try self.connectedDisplay(ref, config, displays)
            let current = DisplayMatcher.assign(config.displays, to: displays)[d.id]
            if let old = current, old != key {
                if config.displays[key] != nil {
                    throw PanelerError(.badInput, "\"\(key)\" already names another display.",
                                     hint: "Forget it first with `paneler displays forget \(key)`, or pick another key.")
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

    static func renameDisplay(_ old: String, to new: String, in config: inout PanelerConfig) {
        config.displays[new] = config.displays.removeValue(forKey: old)
        for i in config.positions.indices {
            if config.positions[i].display == old { config.positions[i].display = new }
            for j in config.positions[i].frames.indices where config.positions[i].frames[j].display == old {
                config.positions[i].frames[j].display = new
            }
        }
        for i in config.layouts.indices {
            config.layouts[i].screens = config.layouts[i].screens.map { $0 == old ? new : $0 }.sorted()
            for j in config.layouts[i].windows.indices where config.layouts[i].windows[j].display == old {
                config.layouts[i].windows[j].display = new
            }
        }
    }

    public struct Forgot: Encodable { var key: String; var removedFrames: Int }

    func displaysForget(_ input: Input) throws -> Forgot {
        let key = try input.requireString("display")
        let force = try input.bool("force") ?? false
        let removed: Int = try changing { config in
            guard config.displays[key] != nil else { throw PanelerError(.unknownDisplay, "No display is named \"\(key)\".") }
            let uses = config.positions.reduce(0) { $0 + $1.frames.filter { $0.display == key }.count }
            let pins = config.positions.filter { $0.display == key }.map(\.id)
            let layouts = config.layouts.filter { $0.screens.contains(key) || $0.windows.contains { $0.display == key } }
            if (uses > 0 || !pins.isEmpty || !layouts.isEmpty) && !force {
                let inLayouts = layouts.isEmpty ? "" : " and \(layouts.count) layout(s)"
                throw PanelerError(.badInput, "\(uses) frame(s), \(pins.count) pinned position(s)\(inLayouts) use \(key).",
                                 hint: "Add --force to remove those frames, unpin those positions and take \(key) out of those layouts too.")
            }
            for i in config.layouts.indices {
                config.layouts[i].screens.removeAll { $0 == key }
                config.layouts[i].windows.removeAll { $0.display == key }
            }
            config.displays[key] = nil
            for i in config.positions.indices {
                config.positions[i].frames.removeAll { $0.display == key }
                if config.positions[i].display == key { config.positions[i].display = nil }
            }
            return uses
        }
        return Forgot(key: key, removedFrames: removed)
    }

    /// A key for a display that has none yet: "laptop" for a built-in screen,
    /// else from its name, unique among `config.displays`.
    static func suggestedKey(for d: DisplayInfo, in config: PanelerConfig) -> String {
        let base = d.builtin ? "laptop" : Validation.slug(from: d.name.isEmpty ? "display" : d.name)
        var key = base == "position" ? "display" : base
        var n = 2
        while config.displays[key] != nil {
            key = "\(base)-\(n)"
            n += 1
        }
        return key
    }

    // MARK: - Positions

    public struct PositionView: Encodable {
        var id: String
        var name: String
        var shortcut: String?
        var keys: String?
        var display: String?
        var fallback: String?
        var dropZone: Bool?
        var frames: [FrameSpec]
        /// Its shortcut is one of macOS's own.
        var warning: String?
        init(_ s: Position) {
            warning = Shortcut.systemUse(s.shortcut)
            dropZone = s.dropZone
            id = s.id
            name = s.name
            shortcut = s.shortcut
            keys = s.shortcut.flatMap { try? Shortcut($0) }?.symbols
            display = s.display
            fallback = s.fallback?.rawValue
            frames = s.frames
        }
    }

    func position(_ ref: String, in config: PanelerConfig) throws -> Position {
        if let s = config.position(ref) { return s }
        if let s = config.positions.first(where: { $0.name.caseInsensitiveCompare(ref) == .orderedSame }) { return s }
        throw PanelerError(.unknownPosition, "There's no position \"\(ref)\".", hint: "Run `paneler positions list`.")
    }

    func positionIndex(_ ref: String, in config: PanelerConfig) throws -> Int {
        let s = try position(ref, in: config)
        return config.positionIndex(s.id)!
    }

    /// Applies an edit to paneler.json, then tells the app.
    @discardableResult
    func changing<T>(_ edit: (inout PanelerConfig) throws -> T) throws -> T {
        let result = try store.update(edit)
        host.configChanged()
        return result
    }

    func positionsAdd(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let name = try input.requireString("name")
        let id = try input.string("id") ?? Validation.slug(from: name)
        guard Validation.isSlug(id) else { throw PanelerError(.badInput, "\"\(id)\" can't be a position id.", hint: "Use lowercase letters, digits and dashes.") }
        guard config.position(id) == nil else {
            throw PanelerError(.positionExists, "There's already a position \"\(id)\".", hint: "Pick another --id.")
        }
        try Agent.requireFreeName(name, id: id, in: config)
        var position = Position(id: id, name: name)
        if let text = try input.string("shortcut") {
            let s = try Shortcut(text)
            try Agent.requireFree(s, in: config)
            position.shortcut = s.description
        }
        if let d = try input.string("display"), !d.isEmpty { position.display = d }
        position.fallback = try input.enumValue("fallback", Fallback.self)
        config.positions.append(position)
        return PositionView(position)
    }

    func positionsRename(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        let name = try input.requireString("name")
        try Agent.requireFreeName(name, in: config, except: config.positions[i].id)
        config.positions[i].name = name
        return PositionView(config.positions[i])
    }

    public struct Removed: Encodable { var removed: String }

    func positionsRemove(_ input: Input, _ config: inout PanelerConfig) throws -> Removed {
        let i = try positionIndex(try input.requireString("position"), in: config)
        let id = config.positions.remove(at: i).id
        // A screen edge that snapped to it goes back to its default, unless a
        // ready-made position of the same id is still there to snap to.
        if var edges = config.zones.edges, DropZones.position(id, in: config) == nil {
            for (edge, target) in edges where target == id { edges[edge] = nil }
            config.zones.edges = edges.isEmpty ? nil : edges
        }
        return Removed(removed: id)
    }

    func positionsSet(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        if input.has("display") {
            let d = try input.string("display") ?? ""
            config.positions[i].display = (d.isEmpty || d == "none") ? nil : d
        }
        if input.has("fallback") { config.positions[i].fallback = try input.enumValue("fallback", Fallback.self) }
        return PositionView(config.positions[i])
    }

    func shortcutSet(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        let s = try Shortcut(try input.requireString("shortcut"))
        try Agent.requireFree(s, in: config, except: config.positions[i].id)
        config.positions[i].shortcut = s.description
        return PositionView(config.positions[i])
    }

    func shortcutClear(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        config.positions[i].shortcut = nil
        return PositionView(config.positions[i])
    }

    func frameSpec(_ input: Input, display: String) throws -> FrameSpec {
        let size = try input.string("size")
        if let size, DisplaySize(size) == nil { throw PanelerError(.badInput, "\"\(size)\" isn't a size like 2560x1440.") }
        let spec = FrameSpec(
            display: display, size: size.flatMap(DisplaySize.init)?.description,
            x: try input.requireDouble("x"), y: try input.requireDouble("y"),
            w: try input.requireDouble("w"), h: try input.requireDouble("h"),
            area: try input.enumValue("area", Area.self), anchor: try input.enumValue("anchor", Anchor.self),
            unit: try input.enumValue("unit", FrameUnit.self)
        )
        if let bad = FrameCheck.problems(x: spec.x, y: spec.y, w: spec.w, h: spec.h, unit: spec.unit).first {
            throw PanelerError(.badInput, "\(bad.field): \(bad.message)")
        }
        return spec
    }

    /// Puts `spec` in the position: replaces the frame for the same display and
    /// resolution, or adds one (`append` adds another to cycle through).
    static func place(_ spec: FrameSpec, in position: inout Position, append: Bool) -> Int {
        if !append, let j = position.frames.firstIndex(where: { $0.sameSlot(as: spec) }) {
            position.frames[j] = spec
            return j
        }
        position.frames.append(spec)
        return position.frames.count - 1
    }

    func frameSet(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        let display = try input.requireString("display")
        guard display == FrameSpec.anyDisplay || config.displays[display] != nil else {
            throw PanelerError(.unknownDisplay, "No display is named \"\(display)\".", hint: "Name it with `paneler displays name`, or use \"*\" for every display.")
        }
        let spec = try frameSpec(input, display: display)
        if let index = try input.int("index") {
            guard config.positions[i].frames.indices.contains(index) else {
                throw PanelerError(.badInput, "\(config.positions[i].name) has no frame \(index).")
            }
            config.positions[i].frames[index] = spec
        } else {
            _ = Agent.place(spec, in: &config.positions[i], append: try input.bool("append") ?? false)
        }
        return PositionView(config.positions[i])
    }

    func frameRemove(_ input: Input, _ config: inout PanelerConfig) throws -> PositionView {
        let i = try positionIndex(try input.requireString("position"), in: config)
        if let index = try input.int("index") {
            guard config.positions[i].frames.indices.contains(index) else {
                throw PanelerError(.badInput, "\(config.positions[i].name) has no frame \(index).")
            }
            config.positions[i].frames.remove(at: index)
            return PositionView(config.positions[i])
        }
        let display = try input.requireString("display")
        let size = try input.string("size").flatMap(DisplaySize.init)?.description
        let before = config.positions[i].frames.count
        config.positions[i].frames.removeAll { $0.display == display && $0.size == size }
        if config.positions[i].frames.count == before {
            throw PanelerError(.badInput, "\(config.positions[i].name) has no frame for \(display)\(size.map { " at \($0)" } ?? "").")
        }
        return PositionView(config.positions[i])
    }

    public struct Captured: Encodable {
        var position: PositionView
        var created: Bool
        var display: String
        var namedDisplay: Bool
        var frame: FrameSpec
        var window: WindowInfo
    }

    /// Saves the window's current frame as the position's frame for its display.
    /// Creates the position (with `name`) and names the display when needed.
    func capture(_ input: Input) throws -> Captured {
        let window = try targetWindow(input)
        let displays = try system.displays()
        guard let d = displayFor(window: window.frame, in: displays) else { throw PanelerError(.noDisplay, "macOS reports no displays.") }
        let ref = try input.requireString("position")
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
            if let existing = try? self.positionIndex(ref, in: config) {
                if onlyNew {
                    throw PanelerError(.positionExists, "There's already a position \"\(config.positions[existing].name)\".",
                                     hint: "Pick another name, or save into that position.")
                }
                i = existing
            } else {
                let name = try input.string("name") ?? ref
                let id = Validation.isSlug(ref) ? ref : Validation.slug(from: ref)
                guard config.position(id) == nil else { throw PanelerError(.positionExists, "There's already a position \"\(id)\".") }
                try Agent.requireFreeName(name, id: id, in: config)
                config.positions.append(Position(id: id, name: name))
                i = config.positions.count - 1
                created = true
            }
            let measuredIn = (area ?? .full) == .full ? d.frame : d.visibleFrame
            let r = window.frame.relative(to: measuredIn).rounded
            let spec = FrameSpec(display: key!, size: perResolution ? d.size : nil, x: r.x, y: r.y, w: r.w, h: r.h, area: area)
            _ = Agent.place(spec, in: &config.positions[i], append: append)
            result = Captured(position: PositionView(config.positions[i]), created: created, display: key!,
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
        /// The display id it went to, for `move --display`.
        var toDisplay: UInt32? = nil
        /// It glided there (`paneler animation`) instead of jumping.
        var animated = false
    }

    /// The window a command acts on: `window` (id), else the first window of
    /// `app` (name or bundle id), else the focused window.
    func targetWindow(_ input: Input) throws -> WindowInfo {
        guard system.hasAccessibility() else {
            throw PanelerError(.noAccessibility, "Paneler isn't allowed to move windows yet.",
                             hint: "Open System Settings › Privacy & Security › Accessibility and turn on Paneler.")
        }
        if let id = try input.int("window") {
            guard let id = UInt32(exactly: id) else {
                throw PanelerError(.badInput, "window must be a window id from `paneler windows list`.")
            }
            return try system.window(id: id)
        }
        if let app = try input.string("app"), !app.isEmpty {
            let all = try system.windows(app: app).filter { !$0.minimized }
            guard let w = all.first else { throw PanelerError(.noWindow, "\(app) has no open window.") }
            return w
        }
        return try system.focusedWindow()
    }

    func apply(_ target: Rect, to window: WindowInfo, placement: Placement?, dryRun: Bool) throws -> Moved {
        if window.fullscreen {
            throw PanelerError(.windowFullscreen, "That window is full screen.", hint: "Leave full screen first (⌃⌘F).")
        }
        if window.minimized { throw PanelerError(.windowMinimized, "That window is minimized.") }
        let requested = target.rounded
        if dryRun { return Moved(window: window, placement: placement, requested: requested, actual: nil, clamped: false, dryRun: true) }
        let animation = SnapAnimation.plan(try store.load().animation, from: window.frame, to: requested,
                                           displays: (try? system.displays()) ?? [])
        let actual = try system.setFrame(requested, of: window, animation: animation)
        snaps.snapped(window.id, from: window.frame, to: actual)
        return Moved(window: window, placement: placement, requested: requested, actual: actual,
                     clamped: !actual.isClose(to: requested, tolerance: 1), dryRun: false, animated: animation != nil)
    }

    func snap(_ input: Input) throws -> Moved {
        let config = try store.load()
        let s = try position(try input.requireString("position"), in: config)
        let window = try targetWindow(input)
        let displays = try system.displays()
        let placement = try PositionResolver.resolve(position: s, config: config, window: window, displays: displays,
                                                 displayOverride: try displayKey(try input.string("display"), config, displays))
        return try apply(placement.target, to: window, placement: placement, dryRun: try input.bool("dryRun") ?? false)
    }

    /// Snaps by position id, for the app's shortcuts.
    public func snap(position id: String) throws -> Moved {
        try snap(Input(["position": .string(id)]))
    }

    /// With x, y, w and h: that exact frame, measured on `display` (default the
    /// window's). With only `display`: the window keeps its place and share of
    /// the screen there. `display` may also be "next" or "previous".
    func move(_ input: Input) throws -> Moved {
        let window = try targetWindow(input)
        let config = try store.load()
        let displays = try system.displays()
        let dryRun = try input.bool("dryRun") ?? false
        guard let here = displayFor(window: window.frame, in: displays) else { throw PanelerError(.noDisplay, "macOS reports no displays.") }
        let frameKeys = ["x", "y", "w", "h"].filter { input.has($0) }
        let ref = try input.string("display").flatMap { $0.isEmpty ? nil : $0 }
        if frameKeys.isEmpty {
            guard let ref else {
                throw PanelerError(.badInput, "Say where to move the window: x, y, w and h, or a display.",
                                 hint: "e.g. `paneler move --display next`, or `paneler move --x 0 --y 0 --w 1280 --h 800`.")
            }
            return try carryWindow(window, to: ref, config: config, displays: displays, dryRun: dryRun)
        }
        let d = try ref.map { try resolveDisplay($0, from: here, config: config, displays: displays) } ?? here
        let spec = try frameSpec(input, display: "")
        let area = spec.effectiveArea == .full ? d.frame : d.visibleFrame
        var moved = try apply(spec.absolute(in: area), to: window, placement: nil, dryRun: dryRun)
        moved.toDisplay = d.id
        return moved
    }

    func preview(_ input: Input) throws -> Placement {
        let config = try store.load()
        let s = try position(try input.requireString("position"), in: config)
        let displays = try system.displays()
        let window: WindowInfo
        if let ref = try input.string("display") {
            let d = try connectedDisplay(ref, config, displays)
            window = WindowInfo(id: 0, app: "", frame: Rect(x: d.frame.midX, y: d.frame.midY, w: 1, h: 1))
            let placement = try PositionResolver.resolve(position: s, config: config, window: window, displays: displays,
                                                     displayOverride: DisplayMatcher.assign(config.displays, to: displays)[d.id])
            try host.preview(placement)
            return placement
        }
        window = try targetWindow(input)
        let placement = try PositionResolver.resolve(position: s, config: config, window: window, displays: displays)
        try host.preview(placement)
        return placement
    }

    // MARK: - Shortcuts, config, sync

    public struct ShortcutCheck: Encodable {
        var position: String?
        var layout: String?
        var action: String?
        var shortcut: String?
        var keys: String?
        var problems: [String]
    }

    /// Positions first, then layouts, then actions. The host keys a layout's
    /// problem as "layout:<id>" and an action's as "action:<id>".
    func shortcutsCheck() throws -> [ShortcutCheck] {
        let config = try store.load()
        let issues = Validation.check(config)
        let registered = host.shortcutProblems()
        func keys(_ s: String?) -> String? { s.flatMap { try? Shortcut($0) }?.symbols }
        let positions = config.positions.map { s in
            var problems = issues.filter { $0.path == "positions[\(s.id)].shortcut" }.map(\.message)
            if let r = registered[s.id] { problems.append(r) }
            return ShortcutCheck(position: s.id, shortcut: s.shortcut, keys: keys(s.shortcut), problems: problems)
        }
        let layouts = config.layouts.map { l in
            var problems = issues.filter { $0.path == "layouts[\(l.id)].shortcut" }.map(\.message)
            if let r = registered["layout:\(l.id)"] { problems.append(r) }
            return ShortcutCheck(layout: l.id, shortcut: l.shortcut, keys: keys(l.shortcut), problems: problems)
        }
        let actions = Action.allCases.compactMap { a -> ShortcutCheck? in
            guard let text = config.shortcuts[a.rawValue] else { return nil }
            var problems = issues.filter { $0.path == "shortcuts.\(a.rawValue)" }.map(\.message)
            if let r = registered[a.hotKeyID] { problems.append(r) }
            return ShortcutCheck(action: a.rawValue, shortcut: text, keys: keys(text), problems: problems)
        }
        return positions + layouts + actions
    }

    public struct Checked: Encodable { var file: String; var ok: Bool; var problems: [ValidationIssue] }

    func configCheck(_ input: Input) throws -> Checked {
        let url = try input.string("file").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? locations.configFile
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            if url == locations.configFile, !FileManager.default.fileExists(atPath: url.path) {
                if let missing = store.missing {
                    return Checked(file: url.path, ok: false, problems: [ValidationIssue(.error, "", missing.message)])
                }
                return Checked(file: url.path, ok: true, problems: [])
            }
            throw PanelerError(.ioFailed, "Couldn't read \(url.path).")
        }
        do {
            let config = try ConfigStore.decode(data)
            let problems = Validation.check(config)
            return Checked(file: url.path, ok: !problems.contains { $0.severity == .error }, problems: problems)
        } catch let e as PanelerError {
            return Checked(file: url.path, ok: false, problems: [ValidationIssue(.error, "", e.message)])
        }
    }

    public struct Login: Encodable {
        var openAtLogin: Bool
        /// Paneler starts again by itself if it quits unexpectedly (a crash);
        /// on whenever Open at login is. Nil when only the app can tell.
        var reopensIfItQuits: Bool?
        /// The running copy is the one macOS reopens.
        var watched: Bool?
    }

    func login(_ open: Bool) -> Login {
        let k = host.keepAlive()
        return Login(openAtLogin: open, reopensIfItQuits: k?.reopensIfItQuits, watched: k?.watched)
    }

    public struct SyncStatus: Encodable {
        var settingsFolder: String
        var local: Bool
        /// Why the settings folder can't be used now, when it can't.
        var problem: String?
        var conflicts: [String]
    }

    func syncStatus() -> SyncStatus {
        SyncStatus(settingsFolder: locations.settings.path, local: locations.settings == locations.local,
                   problem: store.missing?.message, conflicts: store.conflictCopies())
    }

    public struct FolderChanged: Encodable {
        var settingsFolder: String
        var copied: Bool
        var adopted: Bool
        /// `sync.folder.reset`: where the paneler.json this Mac had before
        /// syncing went, when it differed.
        var previous: String?
    }

    /// Moves paneler.json to `path`. If that folder already has one (another Mac
    /// put it there), this Mac adopts it; otherwise this Mac's file is copied in.
    func syncFolderSet(_ input: Input) throws -> FolderChanged {
        let path = (try input.requireString("path") as NSString).expandingTildeInPath
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw PanelerError(.badInput, "\(folder.path) isn't a folder.", hint: "Create it first, e.g. inside your iCloud Drive or Dropbox.")
        }
        let target = ConfigStore(folder: folder)
        let adopted = FileManager.default.fileExists(atPath: target.file.path)
        var copied = false
        if adopted {
            _ = try target.load()
        } else {
            if let missing = store.missing {
                throw PanelerError(.settingsMissing, "\(folder.path) has no paneler.json, and there's nothing to copy there: \(missing.message)",
                                   hint: "Choose the folder that has your settings now, or run `paneler sync reset` first.")
            }
            try target.save(try store.load())
            copied = true
        }
        // The rest of this Mac's choices (its text size) stay.
        var local = LocalState.load(from: locations.local)
        local.settingsFolder = folder.path
        try local.save(to: locations.local)
        locations = Locations(local: locations.local, settings: folder)
        host.configChanged()
        return FolderChanged(settingsFolder: folder.path, copied: copied, adopted: adopted)
    }

    /// Back to a paneler.json on this Mac only, with the settings it uses now.
    /// The synced file stays for the other Macs. When the synced folder isn't
    /// there, this Mac goes back to the file it had before syncing.
    func syncFolderReset() throws -> FolderChanged {
        let own = ConfigStore(folder: locations.local)
        var copied = false
        var previous: URL?
        if store.shared {
            if store.missing == nil {
                previous = try own.replace(from: store)
                copied = true
            } else {
                _ = try own.load()
            }
        }
        var local = LocalState.load(from: locations.local)
        local.settingsFolder = nil
        try local.save(to: locations.local)
        locations = Locations(local: locations.local, settings: locations.local)
        host.configChanged()
        return FolderChanged(settingsFolder: locations.local.path, copied: copied, adopted: !copied, previous: previous?.path)
    }
}
