import Foundation
@testable import PanelerCore

/// Displays that look like Nick's desks.
enum Fixture {
    /// MacBook screen, main, 1512x982.
    static let laptop = DisplayInfo(
        id: 1, uuid: "AAAA-LAPTOP", vendor: 1552, model: 41_234, builtin: true, main: true, name: "Built-in Retina Display",
        frame: Rect(x: 0, y: 0, w: 1512, h: 982), visibleFrame: Rect(x: 0, y: 38, w: 1512, h: 944))
    /// Studio display to the left of the laptop, 2560x1440.
    static let studio = DisplayInfo(
        id: 2, uuid: "BBBB-STUDIO", vendor: 1552, model: 44_592, serial: 777, name: "Studio Display",
        frame: Rect(x: -2560, y: -458, w: 2560, h: 1440), visibleFrame: Rect(x: -2560, y: -425, w: 2560, h: 1407))
    /// Two identical monitors with no serials, right of the laptop.
    static let twinA = DisplayInfo(id: 3, uuid: "CCCC-A", vendor: 7789, model: 100, name: "DELL U2723QE",
                                   frame: Rect(x: 1512, y: 0, w: 1920, h: 1080), scale: 1)
    static let twinB = DisplayInfo(id: 4, uuid: "CCCC-B", vendor: 7789, model: 100, name: "DELL U2723QE",
                                   frame: Rect(x: 3432, y: 0, w: 1920, h: 1080), scale: 1)

    static func config() -> PanelerConfig {
        PanelerConfig(
            displays: [
                "laptop": DisplayEntry(title: "MacBook", match: DisplayMatch(builtin: true), lastSize: "1512x982"),
                "studio": DisplayEntry(title: "Studio", match: DisplayMatch(uuid: "BBBB-STUDIO", vendor: 1552, model: 44_592, serial: 777),
                                       lastSize: "2560x1440"),
            ],
            positions: [
                Position(id: "code", name: "Code", shortcut: "ctrl+opt+cmd+1", frames: [
                    FrameSpec(display: "studio", x: 0, y: 0, w: 1700, h: 1440),
                    FrameSpec(display: "laptop", x: 0, y: 0, w: 1200, h: 900, area: .visible),
                ]),
                Position(id: "chat", name: "Chat", shortcut: "ctrl+opt+cmd+2", frames: [
                    FrameSpec(display: "studio", x: 0, y: 0, w: 860, h: 1440, anchor: .topRight),
                ]),
            ]
        )
    }
}

/// A WindowSystem with windows in memory. `minSize` makes it clamp like a
/// real app with a minimum size.
final class FakeSystem: WindowSystem, @unchecked Sendable {
    var screens: [DisplayInfo]
    var all: [WindowInfo]
    var focused: UInt32
    var trusted = true
    var minSize: (w: Double, h: Double)? = nil
    private(set) var moves: [(UInt32, Rect)] = []
    /// The animation each move asked for, in order.
    private(set) var animations: [SnapAnimation?] = []

    init(displays: [DisplayInfo] = [Fixture.laptop, Fixture.studio], windows: [WindowInfo]? = nil) {
        screens = displays
        all = windows ?? [
            WindowInfo(id: 10, pid: 100, app: "Code", bundleID: "com.microsoft.VSCode", title: "paneler",
                       frame: Rect(x: -2000, y: 0, w: 800, h: 600)),
            WindowInfo(id: 11, pid: 101, app: "Safari", bundleID: "com.apple.Safari", title: "Start",
                       frame: Rect(x: 100, y: 100, w: 800, h: 600)),
        ]
        focused = all.first!.id
    }

    var openDialogs: [FileDialog] = []
    var finder: [FinderWindow] = []
    var sendError: PanelerError?
    /// The app and folder of each jump.
    var sent: [(Int32, String)] = []

    func displays() throws -> [DisplayInfo] { screens }

    func windows(app: String?) throws -> [WindowInfo] {
        guard let app else { return all }
        return all.filter { $0.app.localizedCaseInsensitiveContains(app) || $0.bundleID == app }
    }

    func focusedWindow() throws -> WindowInfo {
        guard let w = all.first(where: { $0.id == focused }) else { throw PanelerError(.noWindow, "No focused window.") }
        return w
    }

    func window(id: UInt32) throws -> WindowInfo {
        guard let w = all.first(where: { $0.id == id }) else { throw PanelerError(.noWindow, "No window \(id).") }
        return w
    }

    func setFrame(_ frame: Rect, of window: WindowInfo, animation: SnapAnimation?) throws -> Rect {
        animations.append(animation)
        var actual = frame
        if let m = minSize {
            actual.w = max(actual.w, m.w)
            actual.h = max(actual.h, m.h)
        }
        moves.append((window.id, frame))
        if let i = all.firstIndex(where: { $0.id == window.id }) { all[i].frame = actual }
        return actual
    }

    func hasAccessibility() -> Bool { trusted }

    /// Where the pointer is, for `windows.restore --held`.
    var pointerAt: ScreenPoint? = nil
    func pointer() -> ScreenPoint? { pointerAt }

    /// Runs between a held window's resize and its move: the pointer moving on.
    var afterResize: (() -> Void)? = nil
    func resizeHeld(_ window: WindowInfo, w: Double, h: Double, origin: () -> ScreenPoint) throws -> Rect {
        guard let i = all.firstIndex(where: { $0.id == window.id }) else { throw PanelerError(.noWindow, "gone") }
        all[i].frame.w = w
        all[i].frame.h = h
        afterResize?()
        let o = origin()
        all[i].frame.x = o.x
        all[i].frame.y = o.y
        moves.append((window.id, all[i].frame))
        return all[i].frame
    }
}

/// A fresh temp folder used as PANELER_HOME.
func tempHome() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("paneler-test-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func agent(_ system: FakeSystem = FakeSystem(), config: PanelerConfig? = Fixture.config()) -> (Agent, URL) {
    let home = tempHome()
    let a = Agent(system: system, locations: Locations.resolve(environment: ["PANELER_HOME": home.path]))
    if let config { try! a.store.save(config) }
    return (a, home)
}

/// Runs a command through the envelope, as the CLI sees it.
func call(_ a: Agent, _ command: String, _ input: [String: JSONValue] = [:]) -> [String: Any] {
    let data = a.handle(command, Input(input))
    return try! JSONSerialization.jsonObject(with: data) as! [String: Any]
}

/// Open and Save windows and Finder windows in memory.
extension FakeSystem: DialogSystem {
    func fileDialogs(pid: Int32?, app: String?) throws -> [FileDialog] {
        guard trusted else { throw PanelerError(.noAccessibility, "Paneler isn't allowed to move windows.") }
        return openDialogs.filter { d in
            (pid == nil || d.pid == pid) && (app == nil || d.app.localizedCaseInsensitiveContains(app!) || d.bundleID == app)
        }
    }

    func send(_ dialog: FileDialog, to folder: String) throws -> Bool {
        if let sendError { throw sendError }
        sent.append((dialog.pid, folder))
        return true
    }

    func finderWindows(id: UInt32?) throws -> [FinderWindow] {
        id == nil ? finder : finder.filter { $0.id == id }
    }
}
