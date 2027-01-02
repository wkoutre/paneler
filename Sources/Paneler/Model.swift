import AppKit
import OSLog
import ApplicationServices
import PanelerCore
import PanelerSystem
import ServiceManagement

/// A display as `displays list` reports it.
struct DisplayRow: Decodable, Identifiable, Equatable {
    var id: String { key ?? "id-\(displayID ?? 0)" }
    var displayID: UInt32?
    var key: String?
    var title: String?
    var connected: Bool
    var name: String?
    var size: String?
    var main: Bool?
    var builtin: Bool?

    enum CodingKeys: String, CodingKey {
        case displayID = "id", key, title, connected, name, size, main, builtin
    }

    var label: String { title ?? name ?? key ?? "Display" }
}

/// One `doctor` check, as the Health page shows it.
struct HealthCheck {
    var id: String
    var status: Status
    var summary: String
    var fix: String?
    var command: String?

    var title: String {
        ["accessibility": "Permission to move windows", "config": "Settings file", "validation": "Settings that need fixing",
         "shortcuts": "Shortcuts", "displays": "Displays", "frames": "Places on each display", "zones": "Drag to snap", "sync": "Sync",
         "login": "Open at login", "command": "The paneler command"][id] ?? id.capitalized
    }
}

struct Health {
    var checks: [HealthCheck]

    init(_ d: [String: Any]) {
        checks = ((d["checks"] as? [[String: Any]]) ?? []).map {
            HealthCheck(id: $0["id"] as? String ?? "", status: Status(rawValue: $0["status"] as? String ?? "") ?? .warn,
                        summary: $0["summary"] as? String ?? "", fix: $0["fix"] as? String, command: $0["command"] as? String)
        }
    }

    var worst: Status { checks.contains { $0.status == .fail } ? .fail : checks.contains { $0.status == .warn } ? .warn : .ok }
    var needsFixing: Int { checks.filter { $0.status != .ok }.count }
}

/// The Settings window's pages, in sidebar order.
enum Page: String, CaseIterable, Identifiable {
    case positions, zones, layouts, displays, hints, folders, health, general
    /// How to hand Paneler to a coding agent (AgentsPane).
    case agents
    /// Every release and what it changed (ChangelogPane).
    case changelog
    var id: String { rawValue }
    var title: String {
        switch self {
        case .zones: return "Drop Zones"
        case .hints: return "Keyboard Hints"
        default: return rawValue.capitalized
        }
    }
    var symbol: String {
        switch self {
        case .positions: return "macwindow"
        case .zones: return "rectangle.dashed"
        case .layouts: return "rectangle.3.group"
        case .displays: return "display.2"
        case .hints: return "keyboard"
        case .folders: return "folder"
        case .health: return "stethoscope"
        case .general: return "gearshape"
        case .agents: return "terminal.fill"
        case .changelog: return "clock.arrow.circlepath"
        }
    }
}

/// What the menu and the Settings window show, and every change they make.
/// Every change runs as an agent command on the agent queue, the same code the
/// `paneler` command runs, so the window and the CLI can't disagree.
@MainActor
final class Model: ObservableObject {
    let agent: Agent
    /// All window and config work happens here, one command at a time, never
    /// on the main thread. The main thread never waits for it.
    let queue = DispatchQueue(label: "paneler.agent", qos: .userInitiated)
    let hotKeys = HotKeys()

    @Published var config = PanelerConfig()
    @Published var configError: String?
    /// `configError` is that the chosen settings folder isn't there.
    @Published var settingsMissing = false
    @Published var displays: [DisplayRow] = []
    /// Connected displays with their frames, for drawing positions to scale.
    @Published var screens: [DisplayInfo] = []
    /// The Settings pages visited, for Back and Forward (⌘[ / ⌘], a mouse's
    /// side buttons, trackpad swipes: NavInput).
    @Published private(set) var pages = NavHistory(Page.positions)
    /// The Settings page showing; the Health page and the menu can change it.
    /// Going to a page is a new place in Back and Forward.
    var page: Page {
        get { pages.current }
        set { if newValue != pages.current { pages.go(to: newValue) } }
    }
    func goBack() { if pages.canGoBack { pages.goBack() } }
    func goForward() { if pages.canGoForward { pages.goForward() } }
    func go(_ direction: NavDirection) { direction == .back ? goBack() : goForward() }
    func can(_ direction: NavDirection) -> Bool { direction == .back ? pages.canGoBack : pages.canGoForward }
    /// The last `doctor` answer, for the Health page and its sidebar badge.
    @Published var health: Health?
    @Published var accessibility = AXIsProcessTrusted()
    @Published var settingsFolder: URL
    @Published var conflicts: [String] = []
    @Published var openAtLogin = LoginAgent.isOn
    /// This Mac's text size. Views draw at it through the design tokens
    /// (TextScale), so a new one shows at once in every window.
    @Published private(set) var textSize = TextSize.standard
    @Published var shortcutProblems: [String: String] = [:]
    /// Why a shortcut is taken: macOS refused to register it, or it is one of
    /// macOS's own. `id` as in `shortcutProblems`.
    func problem(_ id: String, shortcut: String?) -> String? { shortcutProblems[id] ?? Shortcut.systemUse(shortcut) }
    @Published var lastError: String?
    /// macOS's Reduce Motion: snapped windows don't animate while it's on.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The app delegate's: opens the Save Layout panel, on the question
    /// "which layout?" or, given a layout id, on what updating it changes.
    var onSaveLayout: ((String?) -> Void)?

    /// The app whose window "Save Position" and Capture mean: the last app in
    /// front that isn't Paneler.
    var lastApp: NSRunningApplication?

    var onSettingsFolderChange: ((URL) -> Void)?

    /// Chosen in the window: `paneler text-size set`, which answers through
    /// `showTextSize` like a change from the CLI.
    func setTextSize(_ size: TextSize) { run("text-size.set", ["size": .string(size.rawValue)], reload: false) }

    /// Draws Paneler at a text size that is already saved.
    func showTextSize(_ size: TextSize) {
        TextScale.shared.set(size)
        if size != textSize { textSize = size }
    }

    init(agent: Agent) {
        self.agent = agent
        settingsFolder = agent.locations.settings
        showTextSize(LocalState.load(from: agent.locations.local).size)
        hotKeys.onPress = { [weak self] id in
            if id.hasPrefix(Model.layoutPrefix) {
                self?.applyLayout(String(id.dropFirst(Model.layoutPrefix.count)))
            } else if id.hasPrefix(Action.hotKeyPrefix), let action = Action(rawValue: String(id.dropFirst(Action.hotKeyPrefix.count))) {
                switch action {
                case .saveLayout: self?.beginSavingLayout()
                case .showHints: self?.showHints()
                case .chooseFolder: self?.chooseFolder()
                case .nextDisplay, .previousDisplay: self?.moveToDisplay(action)
                }
            } else {
                self?.snap(id)
            }
        }
    }

    // MARK: - Running commands

    /// Runs a command off the main thread, then calls back on it with the
    /// decoded envelope.
    /// `showsErrors: false` when the caller shows a failure itself.
    func run(_ command: String, _ input: [String: JSONValue] = [:], reload: Bool = true, showsErrors: Bool = true,
             then: ((Result<Any?, PanelerFailure>) -> Void)? = nil) {
        let agent = self.agent
        queue.async {
            let data = agent.handle(command, Input(input))
            DispatchQueue.main.async {
                let result = Model.decode(data)
                if showsErrors, case .failure(let f) = result { self.lastError = f.guiText }
                then?(result)
                if reload { self.reload() }
            }
        }
    }

    struct PanelerFailure: Error {
        var code: String
        var message: String
        var hint: String?
        /// What the app shows (a toast, a page, a panel): the message, and a fix
        /// in the app's words. Hints are written for the `paneler` command, so
        /// one that names a command or a flag is left out here.
        var guiText: String {
            switch code {
            case "NO_WINDOW" where message == FrontWindow.panelerInFront.message:
                return "\(message) Click the window you want, then press the shortcut again."
            case "NO_FRAME_FOR_DISPLAY":
                return "\(message) Add a place for this display in Settings › Positions."
            default:
                guard let hint, !hint.contains("`"), !hint.contains("--"), !hint.contains("paneler ") else { return message }
                return "\(message) \(hint)"
            }
        }
    }

    nonisolated static func decode(_ data: Data) -> Result<Any?, PanelerFailure> {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(PanelerFailure(code: "BAD_ANSWER", message: "Paneler gave an answer it can't read."))
        }
        if obj["ok"] as? Bool == true { return .success(obj["data"]) }
        let e = obj["error"] as? [String: Any]
        return .failure(PanelerFailure(code: e?["code"] as? String ?? "?", message: e?["message"] as? String ?? "Something went wrong.",
                                     hint: e?["hint"] as? String))
    }

    /// Re-reads paneler.json and the displays, then re-registers shortcuts.
    /// A broken file keeps the last good shortcuts and says what's wrong.
    func reload() {
        let agent = self.agent
        queue.async {
            let folder = agent.locations.settings
            let store = agent.store
            let loaded = Result { try store.load() }
            let displays = agent.handle("displays.list", Input())
            let screens = (try? agent.system.displays()) ?? []
            let conflicts = store.conflictCopies()
            DispatchQueue.main.async {
                if folder != self.settingsFolder {
                    self.settingsFolder = folder
                    self.onSettingsFolderChange?(folder)
                }
                switch loaded {
                case .success(let c):
                    self.config = c
                    self.configError = nil
                    self.settingsMissing = false
                    self.hotKeys.apply(c.positions + c.layouts.map {
                        Position(id: Model.layoutPrefix + $0.id, name: $0.name, shortcut: $0.shortcut)
                    } + Action.allCases.compactMap { a in
                        c.shortcuts[a.rawValue].map { Position(id: a.hotKeyID, name: a.name, shortcut: $0) }
                    })
                    self.shortcutProblems = self.hotKeys.problems
                case .failure(let e):
                    let e = e as? PanelerError
                    self.settingsMissing = e?.code == .settingsMissing
                    // The missing folder's hint is for the command; the banner says it in the app's words.
                    self.configError = self.settingsMissing ? e?.message : e?.description ?? "Paneler couldn't read it."
                }
                if case .success(let any) = Model.decode(displays), let arr = any as? [Any],
                   let json = try? JSONSerialization.data(withJSONObject: arr),
                   let rows = try? JSONDecoder().decode([DisplayRow].self, from: json) {
                    self.displays = rows
                }
                self.screens = screens
                self.conflicts = conflicts
                self.accessibility = AXIsProcessTrusted()
                self.openAtLogin = LoginAgent.isOn
            }
        }
    }

    // MARK: - Actions

    /// A shortcut or a menu item: snap the front window. Only problems show.
    func snap(_ position: String) {
        let agent = self.agent
        queue.async {
            let data = agent.handle("snap", Input(["position": .string(position)]))
            DispatchQueue.main.async {
                switch Model.decode(data) {
                case .success(let any):
                    if (any as? [String: Any])?["clamped"] as? Bool == true {
                        let app = ((any as? [String: Any])?["window"] as? [String: Any])?["app"] as? String ?? "The app"
                        Overlays.showHUD("\(app) kept its own size.", isError: true)
                    }
                case .failure(let f):
                    if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                    Overlays.showHUD(f.guiText, isError: true)
                }
            }
        }
    }

    /// Next/previous display, from a shortcut or the menu: the same `move
    /// --display next` the CLI runs. Only problems show.
    func moveToDisplay(_ action: Action) {
        guard let ref = action.displayRef else { return }
        let agent = self.agent
        queue.async {
            let data = agent.handle("move", Input(["display": .string(ref)]))
            DispatchQueue.main.async {
                switch Model.decode(data) {
                case .success(let any):
                    if (any as? [String: Any])?["clamped"] as? Bool == true {
                        let app = ((any as? [String: Any])?["window"] as? [String: Any])?["app"] as? String ?? "The app"
                        Overlays.showHUD("\(app) kept its own size.", isError: true)
                    }
                case .failure(let f):
                    if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                    Overlays.showHUD(f.guiText, isError: true)
                }
            }
        }
    }

    // MARK: - Folder jumping

    /// Where Paneler sent an Open or Save window lately, for the Folders page.
    @Published var recentFolders: [String] = []
    private let folderMenu = FolderMenu()

    func refreshRecentFolders() {
        let agent = self.agent
        queue.async {
            let folders = RecentFolders.load(from: agent.locations.local).folders
            DispatchQueue.main.async { self.recentFolders = folders }
        }
    }

    func forgetRecentFolders() {
        run("folders.forget", reload: false) { [weak self] _ in self?.refreshRecentFolders() }
    }

    func addFavoriteFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        run("folders.add", ["path": .string(url.path)])
    }

    /// The choose-folder shortcut and the menu: your folders as a menu over
    /// the Open or Save window showing now.
    func chooseFolder() {
        guard config.folders.isEnabled else {
            Overlays.showHUD("Folder jumping is off. Turn it on in Settings › Folders.", isError: true)
            return
        }
        run("folders.status", reload: false, showsErrors: false) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let f): Overlays.showHUD(f.guiText, isError: true)
            case .success(let any):
                guard let any, let json = try? JSONSerialization.data(withJSONObject: any),
                      let status = try? JSONDecoder().decode(Agent.FoldersStatus.self, from: json) else { return }
                guard let dialog = status.dialog else {
                    if !AXIsProcessTrusted() { self.promptForAccessibility() }
                    Overlays.showHUD(status.notes.first ?? "No app shows an Open or Save window.", isError: true)
                    return
                }
                self.folderMenu.show(status, over: dialog) { [weak self] path in
                    self?.jump(["path": .string(path), "pid": .number(Double(dialog.pid))])
                }
            }
        }
    }

    /// A click on a Finder window, coming from another app. That app usually
    /// shows no Open or Save window, and the click may have closed the Finder
    /// window: then there was nothing to do.
    func jumpToFinderWindow(_ window: CGWindowID, from pid: pid_t) {
        jump(["finderWindow": .number(Double(window)), "pid": .number(Double(pid))], quietly: ["NO_DIALOG", "NO_WINDOW", "NO_ACCESSIBILITY", "PROTECTED_APP"])
    }

    /// Only problems show.
    private func jump(_ input: [String: JSONValue], quietly: Set<String> = []) {
        run("folders.jump", input, reload: false, showsErrors: false) { [weak self] result in
            switch result {
            case .success: self?.refreshRecentFolders()
            case .failure(let f) where quietly.contains(f.code):
                FolderJump.log.info("Click on Finder ignored: \(f.code, privacy: .public)")
            case .failure(let f): Overlays.showHUD(f.guiText, isError: true)
            }
        }
    }

    let hints = HintsOverlay()

    /// Keyboard hints, from their shortcut, the menu or `paneler ui hints`:
    /// labels every control in the window in front (or the scope's), and
    /// typing a label presses it with the same `ui press` the CLI runs.
    /// Pressing the shortcut while hints show closes them.
    func showHints(_ scope: UIScope = UIScope()) {
        if hints.isShowing {
            hints.dismiss(cancelled: true)
            return
        }
        let agent = self.agent
        queue.async {
            let result = Result { try agent.hintControls(scope) }
            DispatchQueue.main.async {
                switch result {
                case .success(let snapshot) where snapshot.controls.isEmpty:
                    self.queue.async { agent.endHints() }
                    Overlays.showHUD("\(snapshot.app) shows no controls Paneler can label.", isError: true)
                case .success(let snapshot):
                    self.hints.show(snapshot.controls, pick: { [weak self] control in
                        self?.pressHint(control)
                    }, close: { [weak self] in
                        self?.queue.async { agent.endHints() }
                    })
                case .failure(let error):
                    let e = error as? PanelerError ?? PanelerError(.ioFailed, "\(error)")
                    if e.code == .noAccessibility { self.promptForAccessibility() }
                    Overlays.showHUD(PanelerFailure(code: e.code.rawValue, message: e.message, hint: e.hint).guiText, isError: true)
                }
            }
        }
    }

    /// A hint is a click without the mouse, so it clicks: a real click at the
    /// control's center, the pointer put back after. AXPress alone answered
    /// success and did nothing on claude.ai's buttons in Brave on Nick's Mac
    /// (macOS 27.2) while a click worked there, as clicks do everywhere.
    private func pressHint(_ control: UIControl) {
        run("ui.press", ["control": .string(control.id), "click": .bool(true)], reload: false, showsErrors: false) { result in
            if case .failure(let f) = result { Overlays.showHUD(f.guiText, isError: true) }
        }
    }

    /// A window let go of during a drag: snap it to the edge or drop zone
    /// under the pointer, the same `zones.drop` as `paneler zones drop`. Only
    /// problems show.
    func dropWindow(_ window: UInt32, at point: ScreenPoint, revealed: Bool) {
        let agent = self.agent
        queue.async {
            let data = agent.handle("zones.drop", Input(["window": .number(Double(window)), "x": .number(point.x),
                                                          "y": .number(point.y), "revealed": .bool(revealed)]))
            DispatchQueue.main.async {
                switch Model.decode(data) {
                case .success(let any):
                    let moved = (any as? [String: Any])?["moved"] as? [String: Any]
                    if moved?["clamped"] as? Bool == true {
                        let app = (moved?["window"] as? [String: Any])?["app"] as? String ?? "The app"
                        Overlays.showHUD("\(app) kept its own size.", isError: true)
                    }
                case .failure(let f):
                    if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                    Overlays.showHUD(f.guiText, isError: true)
                }
            }
        }
    }

    /// A drag started moving `window`: if Paneler snapped it, give it back its
    /// old size, keeping the point at `grab` (from its top-left corner) under
    /// the pointer. Quiet when Paneler didn't snap it.
    func unsnapWindow(_ window: UInt32, grab: ScreenPoint) {
        let agent = self.agent
        guard agent.snaps.has(window) else { return }
        queue.async {
            let data = agent.handle("windows.restore", Input(["window": .number(Double(window)),
                                                              "grabX": .number(grab.x), "grabY": .number(grab.y),
                                                              "held": .bool(true)]))
            DispatchQueue.main.async {
                guard case .failure(let f) = Model.decode(data), f.code != "NOT_SNAPPED", f.code != "NO_WINDOW" else { return }
                if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                Overlays.showHUD(f.guiText, isError: true)
            }
        }
    }

    /// Layout shortcuts register under "layout:<id>", so they never clash
    /// with a position id; `paneler shortcuts check` reads them the same way.
    static let layoutPrefix = "layout:"

    /// A layout's shortcut, a menu item or the Layouts page: put every window
    /// back. Says how many moved, and what it couldn't place.
    func applyLayout(_ id: String, quietWhenAllPlaced: Bool = false) {
        let agent = self.agent
        queue.async {
            let data = agent.handle("layouts.apply", Input(["layout": .string(id)]))
            DispatchQueue.main.async {
                switch Model.decode(data) {
                case .success(let any):
                    let d = any as? [String: Any]
                    let moved = (d?["moved"] as? [Any])?.count ?? 0
                    let missing = (d?["missing"] as? [[String: Any]]) ?? []
                    let name = self.config.layout(id)?.name ?? id
                    if missing.isEmpty {
                        if !quietWhenAllPlaced { Overlays.showHUD("\(name): \(moved) window\(moved == 1 ? "" : "s") in place.") }
                    } else {
                        let apps = Array(Set(missing.compactMap { $0["app"] as? String })).sorted()
                        let desktops = Set(missing.compactMap { $0["desktop"] as? Int })
                        let elsewhere = desktops.isEmpty ? "" : " Windows on other Desktops move when you switch there and press again."
                        Overlays.showHUD("\(name): \(moved) placed. Not placed: \(apps.joined(separator: ", ")).\(elsewhere)", isError: moved == 0)
                    }
                case .failure(let f):
                    if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                    Overlays.showHUD(f.guiText, isError: true)
                }
            }
        }
    }

    /// Displays changed: put back the layout saved for exactly these displays
    /// with auto on. Only when a display came or went: macOS posts the same
    /// notice when the Dock or a resolution changes, and those mustn't move
    /// windows. Waits for the arrangement to settle (macOS posts several
    /// notices while a display connects).
    func applyAutoLayout() {
        autoGeneration += 1
        let generation = autoGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, generation == self.autoGeneration else { return }
            let agent = self.agent
            self.queue.async {
                let ids = Set(((try? agent.system.displays()) ?? []).map(\.id))
                let layout = try? agent.autoLayout()
                DispatchQueue.main.async {
                    guard ids != self.connectedDisplays else { return }
                    let first = self.connectedDisplays == nil
                    self.connectedDisplays = ids
                    if !first, let layout { self.applyLayout(layout.id) }
                }
            }
        }
    }
    private var autoGeneration = 0
    /// The displays connected when Paneler last looked; nil before the first look.
    private var connectedDisplays: Set<UInt32>?

    /// Remembers the displays connected at launch, so the first change is
    /// compared with them.
    func noteDisplays() {
        let agent = self.agent
        queue.async {
            let ids = Set(((try? agent.system.displays()) ?? []).map(\.id))
            DispatchQueue.main.async { if self.connectedDisplays == nil { self.connectedDisplays = ids } }
        }
    }

    /// The window of the app that was in front before Paneler's menu or window.
    var targetInput: [String: JSONValue] {
        guard let app = lastApp, !app.isTerminated else { return [:] }
        return ["app": .string(app.bundleIdentifier ?? app.localizedName ?? "")]
    }

    func capture(into position: String, name: String? = nil, new: Bool = false, append: Bool = false, thisResolution: Bool = false) {
        var input = targetInput
        input["position"] = .string(position)
        if new { input["new"] = .bool(true) }
        if let name { input["name"] = .string(name) }
        if append { input["append"] = .bool(true) }
        if thisResolution { input["thisResolution"] = .bool(true) }
        run("positions.capture", input) { result in
            switch result {
            case .success(let any):
                let d = any as? [String: Any]
                let positionName = (d?["position"] as? [String: Any])?["name"] as? String ?? position
                let display = d?["display"] as? String ?? ""
                Overlays.showHUD("Saved \(positionName) for \(display).")
            case .failure(let f):
                Overlays.showHUD(f.guiText, isError: true)
            }
        }
    }

    /// The window a capture would save: the focused window of the app in
    /// front, never Paneler's own (the window system never returns Paneler's
    /// windows; see FrontWindow). Nil when there is none or no permission.
    func focusedWindow(then: @escaping (WindowInfo?) -> Void) {
        let agent = self.agent
        queue.async {
            let w = try? agent.system.focusedWindow()
            DispatchQueue.main.async { then(w) }
        }
    }

    /// The windows a layout would save now: every app's (never Paneler's own; the
    /// window system leaves them out), minus minimized or full-screen ones.
    func windowsToSave(then: @escaping ([WindowInfo]) -> Void) {
        let agent = self.agent
        queue.async {
            let all = (try? agent.system.windows(app: nil)) ?? []
            let keep = all.filter { !$0.minimized && !$0.fullscreen }
            DispatchQueue.main.async { then(keep) }
        }
    }

    /// The save-layout shortcut, the menu and the Layouts page: the Save
    /// Layout panel, asking which layout or, given one, showing what
    /// updating it changes.
    func beginSavingLayout(updating id: String? = nil) {
        onSaveLayout?(id)
    }

    /// `layouts.save` with these inputs, decoded: the preview (dryRun) and
    /// the save itself both answer what changed.
    func saveLayout(_ input: [String: JSONValue], then: @escaping (Result<Agent.Saved, PanelerFailure>) -> Void) {
        let dryRun = input["dryRun"] == .bool(true)
        run("layouts.save", input, reload: !dryRun, showsErrors: false) { result in
            switch result {
            case .failure(let f): then(.failure(f))
            case .success(let any):
                guard let any, let data = try? JSONSerialization.data(withJSONObject: any),
                      let saved = try? JSONDecoder().decode(Agent.Saved.self, from: data) else {
                    then(.failure(PanelerFailure(code: "BAD_ANSWER", message: "Paneler gave an answer it can't read.")))
                    return
                }
                then(.success(saved))
            }
        }
    }

    /// Runs `doctor`, the same checks as the CLI, for the Health page.
    func checkHealth() {
        run("doctor", reload: false, showsErrors: false) { result in
            if case .success(let any) = result, let d = any as? [String: Any] { self.health = Health(d) }
        }
    }

    /// Shows a place on screen for a moment, as `preview` does.
    func previewPlace(_ target: Rect) { Overlays.preview(target) }

    func preview(_ position: String, display: String) {
        run("preview", ["position": .string(position), "display": .string(display)], reload: false)
    }

    func promptForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibility = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// The Open at Login toggle: the same `login.set` command the CLI runs.
    func setOpenAtLogin(_ on: Bool) {
        run("login.set", ["on": .bool(on)], reload: false) { _ in
            self.openAtLogin = LoginAgent.isOn
        }
    }

    /// Choose Folder… for sync: macOS's folder picker, then the same
    /// `sync.folder.set` the CLI runs.
    func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        run("sync.folder.set", ["path": .string(url.path)])
    }

    /// Import from BTT…: picks an exported preset (BetterTouchTool › Presets ›
    /// Export) and runs the same `import.btt` the CLI runs; `then` gets what to say.
    func importBTT(then: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a preset you exported from BetterTouchTool (Presets › Export)."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            then("Couldn't read \(url.lastPathComponent).")
            return
        }
        run("import.btt", ["json": .string(text)], showsErrors: false) { result in
            switch result {
            case .success(let any): then(PositionsPane.summary(any as? [String: Any] ?? [:]))
            case .failure(let f): then(f.guiText)
            }
        }
    }

    // MARK: - Agent skill

    /// One coding agent on the Agents page, as `agent-skill status` lists it.
    struct SkillRow: Identifiable, Equatable {
        let id: String
        let name: String
        let folder: String
        /// installed, outdated, missing or other (another skill named paneler).
        let state: String
    }

    /// The agents found on this Mac, plus any other agent that already has the
    /// skill. nil until read, or when this build carries no skill.
    @Published var skillRows: [SkillRow]?
    /// What `agent-skill` refused with, such as a build without the skill.
    @Published var skillProblem: String?

    /// Reads `agent-skill status`, the same command the CLI runs.
    func refreshSkill() {
        run("agent-skill.status", reload: false, showsErrors: false) { self.takeSkill($0) }
    }

    /// The agents Install Skill writes to: every row that isn't current and isn't someone else's skill.
    var skillToInstall: [String] {
        (skillRows ?? []).filter { $0.state == "missing" || $0.state == "outdated" }.map(\.id)
    }

    /// Install Skill: the same `agent-skill install --agents …` the CLI runs.
    func installSkill(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        run("agent-skill.install", ["agents": .string(ids.joined(separator: ","))], reload: false, showsErrors: false) { self.takeSkill($0) }
    }

    /// Remove: the same `agent-skill remove --agents <id>` the CLI runs.
    func removeSkill(_ id: String) {
        run("agent-skill.remove", ["agents": .string(id)], reload: false, showsErrors: false) { self.takeSkill($0) }
    }

    private func takeSkill(_ result: Result<Any?, PanelerFailure>) {
        switch result {
        case .success(let any):
            let agents = (any as? [String: Any])?["agents"] as? [[String: Any]] ?? []
            skillRows = agents.map {
                SkillRow(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "",
                         folder: ($0["folder"] as? String ?? "").replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                         state: $0["state"] as? String ?? "missing")
            }
            skillProblem = nil
        case .failure(let f):
            skillProblem = f.guiText
            if f.code == "NOT_AVAILABLE" && f.message.contains("built without its skill") {
                skillRows = nil
            } else {
                // A step may have changed some folders before it failed: show them as they are now.
                run("agent-skill.status", reload: false, showsErrors: false) { result in
                    if case .success = result { let problem = self.skillProblem; self.takeSkill(result); self.skillProblem = problem }
                }
            }
        }
    }

    /// Brings every installed Paneler skill up to this version's (an update
    /// changes SKILL.md), on the agent queue like every other file write.
    func refreshOutdatedSkills() {
        let agent = self.agent
        queue.async {
            let updated = agent.host.agentSkill?.refreshOutdated() ?? []
            if !updated.isEmpty { NSLog("Paneler: updated the skill for %@", updated.map(\.name).joined(separator: ", ")) }
        }
    }

    /// Install the paneler Command: the same `command.install` the CLI runs.
    func installCommand(then: @escaping (String) -> Void) {
        run("command.install", reload: false, showsErrors: false) { result in
            switch result {
            case .success(let any):
                let path = (any as? [String: Any])?["path"] as? String ?? "~/.local/bin/paneler"
                then("Installed at \(path). Run `paneler --help` in a new terminal. If it isn't found, add ~/.local/bin to your PATH: export PATH=\"$HOME/.local/bin:$PATH\"")
            case .failure(let f):
                then(f.guiText)
            }
        }
    }
}
