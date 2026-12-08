import Foundation
import Testing
@testable import PanelerCore

/// Drag to snap. The laptop (0, 0, 1512 × 982, visible from y 38) has the
/// studio on its left (-2560, -458, 2560 × 1440, visible from y -425), so the
/// laptop's left edge and the studio's right edge are shared.
@Suite struct ZonesTests {
    let displays = [Fixture.laptop, Fixture.studio]

    func hit(_ x: Double, _ y: Double, _ config: PanelerConfig = Fixture.config(), revealed: Bool = false,
             system: SystemTiling = .off) -> ZoneHit? {
        DropZones.hit(at: ScreenPoint(x: x, y: y), config: config, displays: displays, revealed: revealed, system: system)
    }

    @Test func edgesSnapToReadyMadeHalvesAndMaximizeByDefault() {
        let left = hit(-2559, 500)
        #expect(left?.kind == .edge)
        #expect(left?.edge == .left)
        #expect(left?.position == "left-half")
        #expect(left?.target == Rect(x: -2560, y: -425, w: 1280, h: 1407))
        #expect(left?.displayID == Fixture.studio.id)

        #expect(hit(1511, 500)?.target == Rect(x: 756, y: 38, w: 756, h: 944))
        let top = hit(700, 0)
        #expect(top?.edge == .top)
        #expect(top?.target == Fixture.laptop.visibleFrame)
    }

    @Test func cornersFromEitherEdge() {
        #expect(hit(1511, 10)?.edge == .topRight)
        #expect(hit(1490, 1)?.edge == .topRight)
        #expect(hit(1511, 10)?.target == Rect(x: 756, y: 38, w: 756, h: 472))
        #expect(hit(1511, 975)?.edge == .bottomRight)
        #expect(hit(-2559, 970)?.edge == .bottomLeft)
        #expect(hit(-2559, -450)?.edge == .topLeft)
    }

    @Test func anEdgeAnotherDisplayTouchesIsNoEdge() {
        // The pointer crosses these on its way between the two displays.
        #expect(hit(1, 500) == nil)
        #expect(hit(-1, 500) == nil)
        // The laptop's top is still an edge right next to the shared side.
        #expect(hit(100, 1)?.edge == .top)
    }

    @Test func theBottomEdgeIsOffUntilYouPickAPosition() {
        var config = Fixture.config()
        #expect(hit(700, 981, config) == nil)
        config.zones.edges = ["bottom": "bottom-half", "left": "off"]
        #expect(hit(700, 981, config)?.target == Rect(x: 0, y: 510, w: 1512, h: 472))
        #expect(hit(-2559, 500, config) == nil)
    }

    @Test func anEdgeCanSnapToYourOwnPosition() {
        var config = Fixture.config()
        config.zones.edges = ["left": "code"]
        #expect(hit(-2559, 500, config)?.target == Rect(x: -2560, y: -458, w: 1700, h: 1440))
        #expect(hit(-2559, 500, config)?.name == "Code")
    }

    @Test func macOSTilingKeepsTheEdgesItHandles() {
        let edgesOnly = SystemTiling(edges: true, top: false)
        #expect(hit(-2559, 500, system: edgesOnly) == nil)
        #expect(hit(1511, 10, system: edgesOnly) == nil)
        #expect(hit(700, 0, system: edgesOnly)?.edge == .top)
        #expect(hit(700, 0, system: SystemTiling(edges: false, top: true)) == nil)
        #expect(SystemTiling(edges: true, top: true).takenEdges.count == 7)
    }

    @Test func turnedOffNothingSnaps() {
        var config = Fixture.config()
        config.zones.enabled = false
        #expect(hit(-2559, 500, config) == nil)
    }

    func zoned() -> PanelerConfig {
        var config = Fixture.config()
        config.positions[0].dropZone = true
        config.positions[1].dropZone = true
        config.positions.append(Position(id: "note", name: "Note", dropZone: true,
                                         frames: [FrameSpec(display: "studio", x: 100, y: 100, w: 400, h: 300)]))
        return config
    }

    @Test func dropZonesCountOnlyWhileTheyShow() {
        let config = zoned()
        #expect(hit(-1000, 500, config) == nil)
        let chat = hit(-500, 500, config, revealed: true)
        #expect(chat?.kind == .zone)
        #expect(chat?.position == "chat")
        #expect(chat?.target == Rect(x: -860, y: -458, w: 860, h: 1440))
    }

    @Test func theSmallestZoneUnderThePointerWins() {
        let config = zoned()
        // Note sits inside Code.
        #expect(hit(-2300, -200, config, revealed: true)?.position == "note")
        #expect(hit(-1000, 500, config, revealed: true)?.position == "code")
        // Nothing on the laptop: Code and Chat have no place there... but Code does.
        #expect(hit(600, 500, config, revealed: true)?.position == "code")
    }

    @Test func edgesComeBeforeZones() {
        #expect(hit(-2559, 500, zoned(), revealed: true)?.kind == .edge)
    }

    @Test func zonesListEachMarkedPositionsPlaceOnADisplay() {
        let shown = DropZones.zones(on: Fixture.studio, config: zoned(), displays: displays)
        #expect(shown.map(\.position) == ["code", "chat", "note"])
        #expect(DropZones.zones(on: Fixture.laptop, config: zoned(), displays: displays).map(\.position) == ["code"])
    }

    @Test func defaultsStayOutOfTheFile() throws {
        let plain = try JSONSerialization.jsonObject(with: Files.encoder.encode(Fixture.config())) as! [String: Any]
        #expect(plain["zones"] == nil)
        var config = Fixture.config()
        config.zones = ZoneSettings(enabled: false, edges: ["bottom": "bottom-half"], reveal: .option)
        config.positions[0].dropZone = true
        let back = try ConfigStore.decode(Files.encoder.encode(config))
        #expect(back.zones == config.zones)
        #expect(back.positions[0].dropZone == true)
    }

    @Test func validationNamesUnknownEdgesAndPositions() {
        var config = Fixture.config()
        config.zones.edges = ["middle": "code", "left": "nowhere", "right": "off", "top": "maximize"]
        let paths = Validation.check(config).filter { $0.severity == .error }.map(\.path)
        #expect(paths == ["zones.edges.left", "zones.edges.middle"])
    }
}

struct TilingHost: AgentHost {
    var tiling: SystemTiling?
    var version: String { "test" }
    func shortcutProblems() -> [String: String] { [:] }
    func preview(_ placement: Placement) throws {}
    func configChanged() {}
    func openAtLogin(_ set: Bool?) throws -> Bool { false }
    func installCommand(shellPath: String?) throws -> InstalledCommand { throw PanelerError(.notAvailable, "") }
    func systemTiling() -> SystemTiling? { tiling }
}

@Suite struct ZoneCommandTests {
    func data(_ r: [String: Any]) -> [String: Any] { r["data"] as? [String: Any] ?? [:] }
    func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }

    @Test func statusListsEveryEdgeAndItsPosition() {
        let (a, _) = agent()
        let s = data(call(a, "zones.status"))
        #expect(s["enabled"] as? Bool == true)
        #expect(s["reveal"] as? String == "shift")
        let edges = s["edges"] as! [[String: Any]]
        #expect(edges.map { $0["edge"] as! String } == ScreenEdge.allCases.map(\.rawValue))
        #expect(edges.first { $0["edge"] as? String == "left" }?["positionName"] as? String == "Left Half")
        #expect(edges.first { $0["edge"] as? String == "bottom" }?["position"] == nil)
    }

    @Test func setTurnsItOffAndPicksTheRevealKey() throws {
        let (a, _) = agent()
        #expect(call(a, "zones.set", ["enabled": .bool(false), "reveal": .string("option")])["ok"] as? Bool == true)
        #expect(try a.store.load().zones == ZoneSettings(enabled: false, reveal: .option))
        _ = call(a, "zones.set", ["enabled": .bool(true), "reveal": .string("shift")])
        #expect(try a.store.load().zones.isDefault)
        #expect(code(call(a, "zones.set", ["reveal": .string("hyper")])) == "BAD_INPUT")
        #expect(code(call(a, "zones.set")) == "BAD_INPUT")
    }

    @Test func edgeSetTakesAPositionOffOrDefault() throws {
        let (a, _) = agent()
        #expect(data(call(a, "zones.edge.set", ["edge": .string("left"), "position": .string("Code")]))["position"] as? String == "code")
        _ = call(a, "zones.edge.set", ["edge": .string("bottom"), "position": .string("bottom-half")])
        _ = call(a, "zones.edge.set", ["edge": .string("top"), "position": .string("off")])
        #expect(try a.store.load().zones.edges == ["left": "code", "bottom": "bottom-half", "top": "off"])
        for edge in ["left", "bottom", "top"] {
            _ = call(a, "zones.edge.set", ["edge": .string(edge), "position": .string("default")])
        }
        #expect(try a.store.load().zones.edges == nil)
        // Setting an edge to what it already does by default writes nothing.
        _ = call(a, "zones.edge.set", ["edge": .string("right"), "position": .string("right-half")])
        _ = call(a, "zones.edge.set", ["edge": .string("bottom"), "position": .string("off")])
        #expect(try a.store.load().zones.edges == nil)
        #expect(code(call(a, "zones.edge.set", ["edge": .string("middle"), "position": .string("code")])) == "BAD_INPUT")
        #expect(code(call(a, "zones.edge.set", ["edge": .string("left"), "position": .string("nowhere")])) == "UNKNOWN_POSITION")
    }

    @Test func removingAPositionAnEdgeUsesPutsTheEdgeBack() throws {
        let (a, _) = agent()
        _ = call(a, "zones.edge.set", ["edge": .string("left"), "position": .string("code")])
        #expect(call(a, "positions.remove", ["position": .string("code")])["ok"] as? Bool == true)
        #expect(try a.store.load().zones.edges == nil)
    }

    @Test func addAndRemoveMarkADropZone() throws {
        let (a, _) = agent()
        #expect(data(call(a, "zones.add", ["position": .string("chat")]))["dropZone"] as? Bool == true)
        let zones = data(call(a, "zones.status"))["zones"] as! [[String: Any]]
        #expect(zones.map { $0["position"] as! String } == ["chat"])
        #expect((zones[0]["displays"] as! [[String: Any]]).map { $0["display"] as! String } == ["studio"])
        _ = call(a, "zones.remove", ["position": .string("chat")])
        #expect(try a.store.load().position("chat")?.dropZone == nil)
    }

    @Test func hitSaysWhatADropThereDoesOrWhyNothing() {
        let (a, _) = agent()
        let left = data(call(a, "zones.hit", ["x": .number(-2559), "y": .number(500)]))
        #expect((left["hit"] as? [String: Any])?["position"] as? String == "left-half")
        let middle = data(call(a, "zones.hit", ["x": .number(-1000), "y": .number(500)]))
        #expect(middle["hit"] == nil)
        #expect((middle["why"] as? String)?.contains("drop zones only count while they show") == true)
        let away = data(call(a, "zones.hit", ["x": .number(9000), "y": .number(500)]))
        #expect((away["why"] as? String)?.hasPrefix("No display") == true)
    }

    @Test func hitLeavesMacOSItsEdges() {
        let sys = FakeSystem()
        let home = tempHome()
        let a = Agent(system: sys, locations: Locations.resolve(environment: ["PANELER_HOME": home.path]),
                      host: TilingHost(tiling: SystemTiling(edges: true, top: true)))
        try! a.store.save(Fixture.config())
        let r = data(call(a, "zones.hit", ["x": .number(-2559), "y": .number(500)]))
        #expect(r["hit"] == nil)
        #expect((r["why"] as? String)?.contains("macOS's own tiling") == true)
        let status = data(call(a, "zones.status"))
        #expect((status["notes"] as! [String]).first?.contains("Desktop & Dock") == true)
        let doctor = data(call(a, "doctor"))
        let zones = (doctor["checks"] as! [[String: Any]]).first { $0["id"] as? String == "zones" }
        #expect(zones?["status"] as? String == "warn")
    }

    @Test func dropMovesTheWindowThere() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let r = call(a, "zones.drop", ["x": .number(-2559), "y": .number(500), "window": .number(10)])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.moves.last?.0 == 10)
        #expect(sys.moves.last?.1 == Rect(x: -2560, y: -425, w: 1280, h: 1407))
        #expect((data(r)["moved"] as? [String: Any])?["clamped"] as? Bool == false)

        // Nothing there: nothing moves.
        let before = sys.moves.count
        _ = call(a, "zones.drop", ["x": .number(-1000), "y": .number(500), "window": .number(10)])
        #expect(sys.moves.count == before)
    }

    @Test func dropNeverMovesPanelersOwnWindows() {
        let me = ProcessInfo.processInfo.processIdentifier
        let sys = FakeSystem(windows: [WindowInfo(id: 20, pid: me, app: "Paneler", frame: Rect(x: 100, y: 100, w: 600, h: 400))])
        let (a, _) = agent(sys)
        let r = call(a, "zones.drop", ["x": .number(-2559), "y": .number(500), "window": .number(20)])
        #expect(code(r) == "BAD_INPUT")
        #expect(sys.moves.isEmpty)
    }
}
