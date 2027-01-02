import Foundation

/// Where the paneler command stands on this Mac, as the app sees it.
public struct CommandLink: Encodable, Sendable {
    /// ~/.local/bin/paneler.
    public var path: String
    /// Where that link points; nil when there's nothing there.
    public var target: String?
    /// The link points at this copy of Paneler's command.
    public var current: Bool
    /// ~/.local/bin is on the caller's PATH; nil when the caller didn't say.
    public var onPath: Bool?
    public init(path: String, target: String?, current: Bool, onPath: Bool?) {
        self.path = path
        self.target = target
        self.current = current
        self.onPath = onPath
    }
}

extension Agent {
    /// One finding. `fix` says what to do in words; `command` is the paneler
    /// command that does it, when there is one.
    public struct DoctorCheck: Encodable, Equatable {
        public enum Status: String, Encodable { case ok, warn, fail }
        public var id: String
        public var status: Status
        public var summary: String
        public var fix: String?
        public var command: String?
    }

    /// `ok` is false only when something fails (Paneler can't do its job);
    /// warnings are things worth fixing that don't stop it.
    public struct Doctor: Encodable {
        public var ok: Bool
        public var checks: [DoctorCheck]
    }

    /// Everything that can stop a shortcut from working, each with its fix.
    func doctor(_ input: Input) throws -> Doctor {
        var checks: [DoctorCheck] = []
        func add(_ id: String, _ status: DoctorCheck.Status, _ summary: String, fix: String? = nil, command: String? = nil) {
            checks.append(DoctorCheck(id: id, status: status, summary: summary, fix: fix, command: command))
        }

        if system.hasAccessibility() {
            add("accessibility", .ok, "Paneler is allowed to move windows.")
        } else {
            add("accessibility", .fail, "Paneler isn't allowed to move windows yet.",
                fix: "Open System Settings › Privacy & Security › Accessibility and turn on Paneler.")
        }

        let config: PanelerConfig
        do {
            config = try store.load()
            add("config", .ok, "\(locations.configFile.path) loads.")
        } catch let e as PanelerError {
            add("config", .fail, e.message, fix: e.hint)
            return Doctor(ok: false, checks: checks)
        }

        let issues = Validation.check(config)
        let errors = issues.filter { $0.severity == .error }
        if issues.isEmpty {
            add("validation", .ok, "paneler.json has no problems.")
        } else {
            let lines = issues.map { "\($0.path): \($0.message)" }.joined(separator: "; ")
            add("validation", errors.isEmpty ? .warn : .fail,
                "\(count(issues.count, "problem")) in paneler.json: \(lines)",
                fix: "Fix each one with the paneler command for that setting, then check again.", command: "paneler config check")
        }

        let problems = host.shortcutProblems()
        let assigned = config.positions.map { ($0.name, $0.shortcut) } + config.layouts.map { ($0.name, $0.shortcut) }
            + Action.allCases.map { ($0.name, config.shortcuts[$0.rawValue]) }
        let taken = assigned.compactMap { name, s in Shortcut.systemUse(s).map { "\(name): \($0)" } }
        if !taken.isEmpty {
            add("shortcuts", .warn, "\(count(taken.count, "shortcut")) also used by macOS or other apps, which no longer get it: \(taken.joined(separator: " "))",
                fix: "Pick another key for each, unless you meant to take it.", command: "paneler shortcuts check")
        }
        if problems.isEmpty, taken.isEmpty {
            let n = config.positions.filter { $0.shortcut != nil }.count + config.layouts.filter { $0.shortcut != nil }.count
                + config.shortcuts.count
            add("shortcuts", .ok, n == 0 ? "No position or layout has a shortcut yet." : "All \(count(n, "shortcut")) work.")
        } else if !problems.isEmpty {
            let lines = problems.sorted { $0.key < $1.key }.map { "\($0.key.replacingOccurrences(of: "layout:", with: "layout ").replacingOccurrences(of: Action.hotKeyPrefix, with: "")): \($0.value)" }.joined(separator: "; ")
            add("shortcuts", .warn, "\(count(problems.count, "shortcut")) didn't register: \(lines)",
                fix: "Pick another key for each.", command: "paneler positions shortcut set <position> <keys>")
        }

        let displays = try system.displays()
        let names = DisplayMatcher.assign(config.displays, to: displays)
        let unnamed = displays.filter { names[$0.id] == nil }
        if unnamed.isEmpty {
            add("displays", .ok, "Every connected display has a name in Paneler.")
        } else {
            for d in unnamed {
                let label = d.name.isEmpty ? "Display \(d.id)" : d.name
                add("displays", .warn, "\(label) (\(d.size)) has no name in Paneler, so only positions made for every display work there.",
                    fix: "Name it, or capture a position on it (that names it too).",
                    command: "paneler displays name \(d.id) --as <key>")
            }
        }

        // A position works on a display when snapping there finds a frame or a
        // scaled one: ask the resolver itself, so this can't drift from it.
        var gaps = 0
        for position in config.positions {
            let targets = position.display.map { key in displays.filter { names[$0.id] == key } } ?? displays.filter { names[$0.id] != nil }
            for d in targets {
                let probe = WindowInfo(id: 0, pid: 0, app: "", title: "", frame: d.frame)
                do {
                    _ = try PositionResolver.resolve(position: position, config: config, window: probe, displays: displays,
                                                 displayOverride: names[d.id])
                } catch let e as PanelerError where e.code == .noFrameForDisplay {
                    gaps += 1
                    add("frames", .warn, e.message,
                        fix: "Move a window onto \(PositionResolver.title(names[d.id]!, config)), put it where \(position.name) should be, and capture it. Or let it scale from another display.",
                        command: "paneler positions capture \(position.id)")
                }
            }
        }
        if gaps == 0 { add("frames", .ok, "Every position has a frame on every connected display it can use.") }

        // Drag to snap: macOS's own tiling answers the same drops at the edges.
        if !config.zones.isEnabled {
            add("zones", .ok, "Drag to snap is off.")
        } else if let tiling = host.systemTiling(), !tiling.takenEdges.isEmpty {
            add("zones", .warn, "macOS's own tiling handles windows dropped at the screen edges, so Paneler's edges are left to it.",
                fix: "In System Settings › Desktop & Dock, turn off \"Drag windows to screen edges to tile\" and \"Drag windows to menu bar to fill screen\". Your drop zones work either way.",
                command: "paneler zones status")
        } else {
            add("zones", .ok, "Windows dropped at a screen edge or on a drop zone snap there.")
        }

        let conflicts = store.conflictCopies()
        if conflicts.isEmpty {
            add("sync", .ok, locations.settings == locations.local
                ? "Settings are on this Mac only." : "Settings sync through \(locations.settings.path).")
        } else {
            add("sync", .warn, "Your sync service left \(count(conflicts.count, "conflicting copy", plural: "conflicting copies")) of paneler.json: \(conflicts.joined(separator: ", ")).",
                fix: "Compare each copy with paneler.json, keep what you want in paneler.json, and delete the copies.",
                command: "paneler sync status")
        }

        if let on = try? host.openAtLogin(nil) {
            if on, let k = host.keepAlive(), !k.watched {
                add("login", .warn, "Paneler opens at login, but this running copy isn't the one macOS reopens if it quits unexpectedly.",
                    fix: "Quit Paneler and open it again.", command: "paneler login status")
            } else if on {
                add("login", .ok, "Paneler opens at login, and opens again by itself if it ever quits unexpectedly.")
            } else {
                add("login", .warn, "Paneler doesn't open at login, so shortcuts stop after a restart.",
                    command: "paneler login set on")
            }
        }

        if let link = host.commandLink(shellPath: try input.string("path")) {
            if link.target == nil {
                add("command", .warn, "The paneler command isn't installed in ~/.local/bin.", command: "paneler command install")
            } else if !link.current {
                add("command", .warn, "\(link.path) points at another copy of Paneler (\(link.target!)).",
                    command: "paneler command install")
            } else if link.onPath == false {
                add("command", .warn, "~/.local/bin isn't on your shell's PATH, so `paneler` needs its full path.",
                    fix: "Add export PATH=\"$HOME/.local/bin:$PATH\" to ~/.zshrc and open a new terminal.")
            } else {
                add("command", .ok, "\(link.path) is installed.")
            }
        }

        return Doctor(ok: !checks.contains { $0.status == .fail }, checks: checks)
    }

    private func count(_ n: Int, _ word: String, plural: String? = nil) -> String {
        "\(n) \(n == 1 ? word : plural ?? word + "s")"
    }
}
