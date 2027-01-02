import Foundation
import Testing
@testable import PanelerCore

/// What a command refuses or warns about, and that it says so about the
/// command and not about paneler.json.
@Suite struct InputChecksTests {
    func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }
    func data(_ r: [String: Any]) -> [String: Any] { r["data"] as? [String: Any] ?? [:] }
    func positions(_ a: Agent) -> [[String: Any]] { call(a, "positions.list")["data"] as? [[String: Any]] ?? [] }

    // MARK: - Shortcuts in use

    @Test(arguments: ["layout", "action"]) func presetsLeaveOffATakenShortcut(owner: String) {
        let (a, _) = agent()
        if owner == "layout" {
            _ = call(a, "layouts.save", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+left")])
        } else {
            _ = call(a, "shortcuts.set", ["action": .string("next-display"), "shortcut": .string("ctrl+opt+left")])
        }
        let r = call(a, "positions.presets.add", ["sets": .string("halves")])
        #expect((data(r)["added"] as? [Any])?.count == 4)
        #expect((data(r)["notes"] as? [String])?.count == 1)
        #expect(positions(a).first { $0["id"] as? String == "left-half" }?["shortcut"] == nil)
    }

    @Test func importLeavesOffALayoutsShortcut() {
        let (a, _) = agent()
        _ = call(a, "layouts.save", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+cmd+3")])
        let json = BTT.preset([BTT.key(20, name: "Left", actions: [BTT.custom(BTT.leftHalf)])])
        let r = call(a, "import.btt", ["json": .string(json)])
        let imported = data(r)["imported"] as? [[String: Any]]
        #expect(imported?.count == 1)
        #expect((imported?.first?["notes"] as? [String])?.contains { $0.contains("already the shortcut for \"desk\"") } == true)
    }

    @Test(arguments: ["ctrl+opt+cmd+9", "ctrl+opt+cmd+1"]) func addRefusesATakenShortcut(keys: String) {
        let (a, _) = agent()
        _ = call(a, "layouts.save", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+cmd+9")])
        #expect(code(call(a, "positions.add", ["name": .string("N"), "shortcut": .string(keys)])) == "SHORTCUT_TAKEN")
    }

    @Test func aBadChangeIsNotABadFile() {
        let (a, _) = agent()
        #expect(code(call(a, "positions.add", ["name": .string("N"), "display": .string("nope")])) == "BAD_INPUT")
        #expect(positions(a).count == 2)
    }

    // MARK: - Frames

    @Test func starFrameServesAResolutionWithNoFrame() throws {
        var c = Fixture.config()
        c.positions = [Position(id: "p", name: "P", frames: [
            FrameSpec(display: "laptop", size: "1728x1117", x: 0, y: 0, w: 800, h: 600),
            FrameSpec(display: "*", x: 0, y: 0, w: 50, h: 100, area: .visible, unit: .percent),
        ])]
        let sys = FakeSystem()
        sys.focused = 11 // Safari, on the laptop at 1512x982
        let (a, _) = agent(sys, config: c)
        #expect(call(a, "snap", ["position": .string("p")])["ok"] as? Bool == true)
        #expect(sys.all[1].frame == Rect(x: 0, y: 38, w: 756, h: 944))
        let shown = PositionResolver.places(of: c.positions[0], config: c, on: Fixture.laptop, displays: [Fixture.laptop])
        #expect(shown.places == [Rect(x: 0, y: 38, w: 756, h: 944)])
    }

    @Test func aNamelessDisplaySkipsStarFramesForOtherResolutions() {
        let p = Position(id: "p", name: "P", frames: [
            FrameSpec(display: "*", size: "1000x1000", x: 1, y: 1, w: 1, h: 1), FrameSpec(display: "*", x: 2, y: 2, w: 2, h: 2)])
        #expect(PositionResolver.frames(of: p, for: nil, size: "1512x982").map(\.0) == [1])
        #expect(PositionResolver.frames(of: p, for: nil, size: "1000x1000").map(\.0) == [0])
    }

    @Test(arguments: [(1e300, 100.0, "points"), (200_000, 100, "points"), (0, 0, "points"), (0, -100, "points"), (0, 500, "percent")])
    func framesNeedNumbersADisplayCanHave(x: Double, w: Double, unit: String) {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let frame: [String: JSONValue] = ["x": .number(x), "y": .number(0), "w": .number(w), "h": .number(100), "unit": .string(unit)]
        #expect(code(call(a, "move", frame)) == "BAD_INPUT")
        #expect(sys.moves.isEmpty)
        let set = frame.merging(["position": .string("code"), "display": .string("laptop")]) { a, _ in a }
        #expect(code(call(a, "positions.frame.set", set)) == "BAD_INPUT")
    }

    @Test func configCheckNamesAFrameNoDisplayReaches() {
        var c = Fixture.config()
        c.positions[0].frames[0].x = 1e300
        #expect(Validation.check(c).contains { $0.severity == .warning && $0.path == "positions[code].frames[0].x" })
    }

    @Test func aFileWithAnOversizedFrameStillTakesChanges() {
        var c = Fixture.config()
        c.positions[0].frames[0].w = 1_000_000
        let (a, _) = agent(config: c)
        #expect(call(a, "positions.rename", ["position": .string("chat"), "name": .string("Talk")])["ok"] as? Bool == true)
    }

    @Test func aPercentOffsetGoesLeftOfCenter() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let r = call(a, "move", ["x": .number(-10), "y": .number(0), "w": .number(50), "h": .number(80),
                                 "unit": .string("percent"), "anchor": .string("center")])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.moves.count == 1)
    }

    // MARK: - macOS's shortcuts

    @Test func macOSShortcutsAreSaidEverywhere() {
        let (a, _) = agent()
        let set = call(a, "positions.shortcut.set", ["position": .string("code"), "shortcut": .string("cmd+c")])
        #expect((data(set)["warning"] as? String)?.contains("Copy") == true)
        let check = (call(a, "shortcuts.check")["data"] as! [[String: Any]])[0]
        #expect((check["problems"] as? [String])?.count == 1)
        let doctor = (data(call(a, "doctor"))["checks"] as! [[String: Any]]).filter { $0["id"] as? String == "shortcuts" }
        #expect(doctor.count == 1)
        #expect(doctor.first?["status"] as? String == "warn")
        #expect((doctor.first?["summary"] as? String)?.contains("Code: cmd+c") == true)
        let action = call(a, "shortcuts.set", ["action": .string("next-display"), "shortcut": .string("cmd+q")])
        #expect(data(action)["warning"] != nil)
        #expect(data(call(a, "positions.shortcut.set", ["position": .string("chat"), "shortcut": .string("ctrl+opt+c")]))["warning"] == nil)
    }

    // MARK: - Names

    @Test func twoPositionsCantShareAName() {
        let (a, _) = agent()
        #expect(code(call(a, "positions.rename", ["position": .string("code"), "name": .string("Chat")])) == "POSITION_EXISTS")
        #expect(code(call(a, "positions.add", ["name": .string("CHAT "), "id": .string("chat-2")])) == "POSITION_EXISTS")
        #expect(code(call(a, "positions.capture", ["position": .string("third"), "name": .string("chat")])) == "POSITION_EXISTS")
        #expect(call(a, "positions.rename", ["position": .string("chat"), "name": .string("CHAT")])["ok"] as? Bool == true)
    }

    @Test func twoLayoutsCantShareAName() {
        let (a, _) = agent()
        _ = call(a, "layouts.save", ["layout": .string("Desk")])
        #expect(code(call(a, "layouts.save", ["layout": .string("other"), "name": .string("desk")])) == "LAYOUT_EXISTS")
        _ = call(a, "layouts.save", ["layout": .string("Home")])
        #expect(code(call(a, "layouts.rename", ["layout": .string("home"), "name": .string("Desk")])) == "LAYOUT_EXISTS")
    }

    @Test func importedAndReadyMadePositionsGetAFreeName() {
        let (a, _) = agent()
        _ = call(a, "positions.rename", ["position": .string("code"), "name": .string("Left Half")])
        _ = call(a, "positions.presets.add", ["sets": .string("halves")])
        let json = BTT.preset([20, 21].map { BTT.key($0, name: "Mine", actions: [BTT.custom(BTT.leftHalf)]) })
        _ = call(a, "import.btt", ["json": .string(json)])
        let names = positions(a).compactMap { $0["name"] as? String }
        #expect(names.contains("Left Half 2") && names.contains("Mine") && names.contains("Mine 2"))
        #expect(Set(names).count == names.count)
    }

    @Test func aNewIdCantHideAName() {
        let (a, _) = agent()
        _ = call(a, "positions.rename", ["position": .string("code"), "name": .string("Maximize")])
        #expect(code(call(a, "positions.add", ["name": .string("Big"), "id": .string("maximize")])) == "POSITION_EXISTS")
        #expect(code(call(a, "positions.rename", ["position": .string("chat"), "name": .string("CODE")])) == "POSITION_EXISTS")
        let sets = Presets.all.filter { $0.positions.contains { $0.id == "maximize" } }.map(\.id)
        let added = call(a, "positions.presets.add", ["sets": .string(sets[0])])
        #expect((data(added)["skipped"] as? [[String: Any]])?.contains { $0["id"] as? String == "maximize" } == true)
        let json = BTT.preset([BTT.key(20, name: "Maximize", actions: [BTT.custom(BTT.leftHalf)])])
        _ = call(a, "import.btt", ["json": .string(json)])
        #expect(positions(a).contains { $0["id"] as? String == "maximize-2" && $0["name"] as? String == "Maximize 2" })
        _ = call(a, "layouts.save", ["layout": .string("desk")])
        _ = call(a, "layouts.rename", ["layout": .string("desk"), "name": .string("Work")])
        #expect(code(call(a, "layouts.save", ["layout": .string("work!"), "name": .string("Other")])) == "LAYOUT_EXISTS")
    }

    @Test func aFileWithTwoLayoutsOfOneNameWarns() {
        var c = Fixture.config()
        c.layouts = ["desk", "desk-2"].map { Layout(id: $0, name: "Work", screens: [], windows: []) }
        #expect(Validation.check(c).contains { $0.severity == .warning && $0.path == "layouts[desk-2].name" })
    }

    @Test func aFileWithTwoOfOneNameWarns() {
        var c = Fixture.config()
        c.positions[0].name = "chat"
        #expect(Validation.check(c).contains { $0.severity == .warning && $0.path == "positions[code].name" })
    }
}
