import AppKit
import ApplicationServices
import PerchCore
import PerchSystem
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

/// What the menu and the Settings window show, and every change they make.
/// Every change runs as an agent command on the agent queue, the same code the
/// `perch` command runs, so the window and the CLI can't disagree.
@MainActor
final class Model: ObservableObject {
    let agent: Agent
    /// All window and config work happens here, one command at a time, never
    /// on the main thread. The main thread never waits for it.
    let queue = DispatchQueue(label: "perch.agent", qos: .userInitiated)
    let hotKeys = HotKeys()

    @Published var config = PerchConfig()
    @Published var configError: String?
    @Published var displays: [DisplayRow] = []
    @Published var accessibility = AXIsProcessTrusted()
    @Published var settingsFolder: URL
    @Published var conflicts: [String] = []
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled
    @Published var shortcutProblems: [String: String] = [:]
    @Published var lastError: String?

    /// The app whose window "Save Spot" and Capture mean: the last app in
    /// front that isn't Perch.
    var lastApp: NSRunningApplication?

    var onSettingsFolderChange: ((URL) -> Void)?

    init(agent: Agent) {
        self.agent = agent
        settingsFolder = agent.locations.settings
        hotKeys.onPress = { [weak self] id in self?.snap(id) }
    }

    // MARK: - Running commands

    /// Runs a command off the main thread, then calls back on it with the
    /// decoded envelope.
    func run(_ command: String, _ input: [String: JSONValue] = [:], reload: Bool = true,
             then: ((Result<Any?, PerchFailure>) -> Void)? = nil) {
        let agent = self.agent
        queue.async {
            let data = agent.handle(command, Input(input))
            DispatchQueue.main.async {
                let result = Model.decode(data)
                if case .failure(let f) = result { self.lastError = f.text }
                then?(result)
                if reload { self.reload() }
            }
        }
    }

    struct PerchFailure: Error {
        var code: String
        var message: String
        var hint: String?
        var text: String { hint.map { "\(message) \($0)" } ?? message }
    }

    nonisolated static func decode(_ data: Data) -> Result<Any?, PerchFailure> {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(PerchFailure(code: "BAD_ANSWER", message: "Perch gave an answer it can't read."))
        }
        if obj["ok"] as? Bool == true { return .success(obj["data"]) }
        let e = obj["error"] as? [String: Any]
        return .failure(PerchFailure(code: e?["code"] as? String ?? "?", message: e?["message"] as? String ?? "Something went wrong.",
                                     hint: e?["hint"] as? String))
    }

    /// Re-reads perch.json and the displays, then re-registers shortcuts.
    /// A broken file keeps the last good shortcuts and says what's wrong.
    func reload() {
        let agent = self.agent
        queue.async {
            let folder = agent.locations.settings
            let store = agent.store
            let loaded = Result { try store.load() }
            let displays = agent.handle("displays.list", Input())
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
                    self.hotKeys.apply(c.spots)
                    self.shortcutProblems = self.hotKeys.problems
                case .failure(let e):
                    self.configError = (e as? PerchError)?.description ?? "\(e)"
                }
                if case .success(let any) = Model.decode(displays), let arr = any as? [Any],
                   let json = try? JSONSerialization.data(withJSONObject: arr),
                   let rows = try? JSONDecoder().decode([DisplayRow].self, from: json) {
                    self.displays = rows
                }
                self.conflicts = conflicts
                self.accessibility = AXIsProcessTrusted()
                self.openAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    // MARK: - Actions

    /// A shortcut or a menu item: snap the front window. Only problems show.
    func snap(_ spot: String) {
        let agent = self.agent
        queue.async {
            let data = agent.handle("snap", Input(["spot": .string(spot)]))
            DispatchQueue.main.async {
                switch Model.decode(data) {
                case .success(let any):
                    if (any as? [String: Any])?["clamped"] as? Bool == true {
                        let app = ((any as? [String: Any])?["window"] as? [String: Any])?["app"] as? String ?? "The app"
                        Overlays.showHUD("\(app) kept its own size.", isError: true)
                    }
                case .failure(let f):
                    if f.code == "NO_ACCESSIBILITY" { self.promptForAccessibility() }
                    Overlays.showHUD(f.text, isError: true)
                }
            }
        }
    }

    /// The window of the app that was in front before Perch's menu or window.
    var targetInput: [String: JSONValue] {
        guard let app = lastApp, !app.isTerminated else { return [:] }
        return ["app": .string(app.bundleIdentifier ?? app.localizedName ?? "")]
    }

    func capture(into spot: String, name: String? = nil, append: Bool = false, thisResolution: Bool = false) {
        var input = targetInput
        input["spot"] = .string(spot)
        if let name { input["name"] = .string(name) }
        if append { input["append"] = .bool(true) }
        if thisResolution { input["thisResolution"] = .bool(true) }
        run("spots.capture", input) { result in
            switch result {
            case .success(let any):
                let d = any as? [String: Any]
                let spotName = (d?["spot"] as? [String: Any])?["name"] as? String ?? spot
                let display = d?["display"] as? String ?? ""
                Overlays.showHUD("Saved \(spotName) for \(display).")
            case .failure(let f):
                Overlays.showHUD(f.text, isError: true)
            }
        }
    }

    func preview(_ spot: String, display: String) {
        run("preview", ["spot": .string(spot), "display": .string(display)], reload: false)
    }

    func promptForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibility = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastError = "Couldn't change Open at Login: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Links the `perch` command inside the app into ~/.local/bin.
    func installCommand() -> String {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/perch")
        guard FileManager.default.fileExists(atPath: helper.path) else {
            return "This copy of Perch has no perch command inside (a development build)."
        }
        let bin = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin")
        let link = bin.appendingPathComponent("perch")
        do {
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: helper)
        } catch {
            return "Couldn't link \(link.path): \(error.localizedDescription)"
        }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return path.split(separator: ":").contains(Substring(bin.path))
            ? "Installed. Run `perch --help` in a new terminal."
            : "Installed at \(link.path). Add ~/.local/bin to your PATH: export PATH=\"$HOME/.local/bin:$PATH\""
    }
}
