import Foundation
import Testing
@testable import PanelerCore

/// Moving the front window to the next or previous display, and the
/// shortcuts for it.
@Suite struct DisplayMoveTests {
    // Reading order of the fixtures: studio (x -2560), laptop (x 0), twinA (x 1512).

    @Test func nextAndPreviousFollowReadingOrderAndWrap() throws {
        let all = [Fixture.laptop, Fixture.twinA, Fixture.studio]
        #expect(try Agent.display(.next, from: Fixture.studio, among: all).id == Fixture.laptop.id)
        #expect(try Agent.display(.next, from: Fixture.laptop, among: all).id == Fixture.twinA.id)
        #expect(try Agent.display(.next, from: Fixture.twinA, among: all).id == Fixture.studio.id)
        #expect(try Agent.display(.previous, from: Fixture.studio, among: all).id == Fixture.twinA.id)
        #expect(try Agent.display(.previous, from: Fixture.laptop, among: all).id == Fixture.studio.id)
        #expect(throws: PanelerError.self) { try Agent.display(.next, from: Fixture.laptop, among: [Fixture.laptop]) }
    }

    @Test func aHalfStaysAHalf() {
        // Left half of the laptop's visible area → left half of the studio's.
        let left = Rect(x: 0, y: 38, w: 756, h: 944)
        #expect(Agent.carry(left, from: Fixture.laptop, to: Fixture.studio) == Rect(x: -2560, y: -425, w: 1280, h: 1407))
        // And back again.
        #expect(Agent.carry(Rect(x: -1280, y: -425, w: 1280, h: 1407), from: Fixture.studio, to: Fixture.laptop)
            == Rect(x: 756, y: 38, w: 756, h: 944))
    }

    @Test func staysInsideTheTargetsVisibleArea() {
        // Hanging off the laptop's right edge: lands wholly on the twin.
        let r = Agent.carry(Rect(x: 1400, y: 38, w: 800, h: 600), from: Fixture.laptop, to: Fixture.twinA)
        #expect(r.minX >= Fixture.twinA.frame.minX && r.maxX <= Fixture.twinA.frame.maxX)
        #expect(r.minY >= Fixture.twinA.frame.minY && r.maxY <= Fixture.twinA.frame.maxY)
        // Bigger than the target: shrinks to fit it.
        let big = Agent.carry(Rect(x: -2560, y: -425, w: 2560, h: 1407), from: Fixture.studio, to: Fixture.twinA)
        #expect(big == Fixture.twinA.visibleFrame)
    }

    @Test func moveToNextDisplayMovesTheFocusedWindow() {
        let sys = FakeSystem(displays: [Fixture.laptop, Fixture.studio, Fixture.twinA])
        sys.focused = 11 // Safari, on the laptop
        sys.all[1].frame = Rect(x: 0, y: 38, w: 756, h: 944)
        let (a, _) = agent(sys)
        let r = call(a, "move", ["display": .string("next")])
        #expect(r["ok"] as? Bool == true, "\(r)")
        #expect(sys.moves.last! == (11, Rect(x: 1512, y: 0, w: 960, h: 1080)))
        #expect((r["data"] as? [String: Any])?["toDisplay"] as? Int == 3)
        // Previous twice goes back past the laptop to the studio.
        _ = call(a, "move", ["display": .string("previous")])
        #expect(sys.moves.last!.1 == Rect(x: 0, y: 38, w: 756, h: 944))
        _ = try? a.run(action: .previousDisplay)
        #expect(sys.moves.last!.1 == Rect(x: -2560, y: -425, w: 1280, h: 1407))
        // Nothing in paneler.json changed.
        #expect(try! a.store.load() == { var c = Fixture.config(); c.schema = PanelerConfig.schemaURL; return c }())
    }

    @Test func moveToANamedDisplayAndDryRun() {
        let sys = FakeSystem()
        sys.focused = 11
        sys.all[1].frame = Rect(x: 0, y: 38, w: 756, h: 944)
        let (a, _) = agent(sys)
        let r = call(a, "move", ["display": .string("studio"), "dryRun": .bool(true)])
        #expect(((r["data"] as? [String: Any])?["requested"] as? [String: Any])?["w"] as? Double == 1280)
        #expect(sys.moves.isEmpty)
    }

    @Test func aFrameCanBeMeasuredOnTheNextDisplay() {
        let sys = FakeSystem()
        sys.focused = 11 // on the laptop; next wraps to the studio
        let (a, _) = agent(sys)
        let r = call(a, "move", ["x": .number(10), "y": .number(20), "w": .number(640), "h": .number(480), "display": .string("next")])
        #expect(r["ok"] as? Bool == true, "\(r)")
        #expect(sys.moves.last!.1 == Rect(x: -2550, y: -438, w: 640, h: 480))
    }

    @Test func refusesWithOneDisplayOrNothingToDo() {
        let sys = FakeSystem(displays: [Fixture.laptop])
        sys.focused = 11
        let (a, _) = agent(sys)
        let one = call(a, "move", ["display": .string("next")])["error"] as? [String: Any]
        #expect(one?["code"] as? String == "ONE_DISPLAY")
        let none = call(a, "move")["error"] as? [String: Any]
        #expect(none?["code"] as? String == "BAD_INPUT")
        #expect((none?["hint"] as? String)?.contains("--display next") == true)
        #expect(sys.moves.isEmpty)
    }

    @Test func refusesAFullScreenWindow() {
        let sys = FakeSystem()
        sys.all[0].fullscreen = true
        let (a, _) = agent(sys)
        #expect((call(a, "move", ["display": .string("next")])["error"] as? [String: Any])?["code"] as? String == "WINDOW_FULLSCREEN")
        #expect(sys.moves.isEmpty)
    }

    // MARK: - Shortcuts

    @Test func actionShortcutsSetClearAndList() throws {
        let (a, _) = agent()
        let set = call(a, "shortcuts.set", ["action": .string("next-display"), "shortcut": .string("ctrl+opt+cmd+right")])
        #expect(set["ok"] as? Bool == true, "\(set)")
        #expect((set["data"] as? [String: Any])?["keys"] as? String == "⌃⌥⌘→")
        #expect(try a.store.load().shortcuts == ["next-display": "ctrl+opt+cmd+right"])

        let list = call(a, "shortcuts.list")["data"] as! [[String: Any]]
        #expect(list.map { $0["action"] as? String } == ["next-display", "previous-display", "save-layout", "show-hints", "choose-folder"])
        #expect(list[1]["shortcut"] == nil)

        let check = call(a, "shortcuts.check")["data"] as! [[String: Any]]
        #expect(check.contains { $0["action"] as? String == "next-display" && ($0["problems"] as? [Any])?.isEmpty == true })

        _ = call(a, "shortcuts.clear", ["action": .string("next-display")])
        #expect(try a.store.load().shortcuts.isEmpty)
    }

    @Test func actionShortcutsNeverShareKeysWithPositions() {
        let (a, _) = agent()
        // The Code position holds ⌃⌥⌘1.
        let taken = call(a, "shortcuts.set", ["action": .string("previous-display"), "shortcut": .string("ctrl+opt+cmd+1")])
        #expect((taken["error"] as? [String: Any])?["code"] as? String == "SHORTCUT_TAKEN")
        // And the other way round.
        _ = call(a, "shortcuts.set", ["action": .string("next-display"), "shortcut": .string("ctrl+opt+cmd+right")])
        let back = call(a, "positions.shortcut.set", ["position": .string("chat"), "shortcut": .string("ctrl+opt+cmd+right")])
        let e = back["error"] as? [String: Any]
        #expect(e?["code"] as? String == "SHORTCUT_TAKEN")
        #expect((e?["hint"] as? String)?.contains("paneler shortcuts clear next-display") == true)
        // Setting the same action again to its own keys is fine.
        #expect(call(a, "shortcuts.set", ["action": .string("next-display"), "shortcut": .string("ctrl+opt+cmd+right")])["ok"] as? Bool == true)
    }

    @Test func unknownActionsAreRefused() {
        let (a, _) = agent()
        let r = call(a, "shortcuts.set", ["action": .string("fly"), "shortcut": .string("ctrl+opt+cmd+f")])
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        var c = Fixture.config()
        c.shortcuts = ["fly": "ctrl+opt+cmd+f", "next-display": "ctrl+opt+cmd+1"]
        let issues = Validation.check(c)
        #expect(issues.contains { $0.path == "shortcuts.fly" && $0.severity == .error })
        #expect(issues.contains { $0.path == "shortcuts.next-display" && $0.message.contains("already the shortcut") })
    }

    @Test func shortcutsRoundTripThroughTheFile() throws {
        var c = Fixture.config()
        c.shortcuts = ["previous-display": "ctrl+opt+cmd+left"]
        let data = try Files.encoder.encode(c)
        #expect(try ConfigStore.decode(data).shortcuts == c.shortcuts)
        // An empty map isn't written.
        let plain = try JSONSerialization.jsonObject(with: Files.encoder.encode(Fixture.config())) as! [String: Any]
        #expect(plain["shortcuts"] == nil)
    }
}
