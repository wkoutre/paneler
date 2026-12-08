import Foundation
import Testing
@testable import PanelerCore

@Suite struct AgentTests {
    @Test func envelopeShape() {
        let (a, _) = agent()
        let ok = call(a, "positions.list")
        #expect(ok["version"] as? Int == 1)
        #expect(ok["ok"] as? Bool == true)
        #expect((ok["data"] as? [[String: Any]])?.map { $0["id"] as? String } == ["code", "chat"])
        #expect((ok["data"] as? [[String: Any]])?.first?["keys"] as? String == "⌃⌥⌘1")

        let bad = call(a, "fly")
        #expect(bad["ok"] as? Bool == false)
        #expect((bad["error"] as? [String: Any])?["code"] as? String == "UNKNOWN_COMMAND")
    }

    @Test func everyListedCommandIsHandled() {
        let (a, _) = agent()
        for c in Agent.commands {
            let r = call(a, c)
            let code = (r["error"] as? [String: Any])?["code"] as? String
            #expect(code != "UNKNOWN_COMMAND", "\(c)")
        }
    }

    @Test func supportGivesThePolarLink() {
        let (a, _) = agent()
        let r = call(a, "support")
        let data = r["data"] as? [String: Any]
        #expect((data?["url"] as? String)?.hasPrefix("https://buy.polar.sh/") == true)
        #expect((data?["text"] as? String)?.isEmpty == false)
    }

    @Test func snapMovesTheFocusedWindowExactly() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let r = call(a, "snap", ["position": .string("code")])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.moves.last?.1 == Rect(x: -2560, y: -458, w: 1700, h: 1440))
        let data = r["data"] as! [String: Any]
        #expect(data["clamped"] as? Bool == false)
        #expect((data["placement"] as? [String: Any])?["display"] as? String == "studio")
    }

    @Test func snapByNameAppAndWindowId() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        // "Code" by name, Safari's window by app: Safari is on the laptop.
        #expect(call(a, "snap", ["position": .string("Code"), "app": .string("safari")])["ok"] as? Bool == true)
        #expect(sys.moves.last! == (11, Rect(x: 0, y: 38, w: 1200, h: 900)))
        #expect(call(a, "snap", ["position": .string("code"), "window": .number(11), "display": .string("studio")])["ok"] as? Bool == true)
        #expect(sys.moves.last! == (11, Rect(x: -2560, y: -458, w: 1700, h: 1440)))
    }

    @Test func dryRunMovesNothing() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let r = call(a, "snap", ["position": .string("code"), "dryRun": .bool(true)])
        #expect((r["data"] as? [String: Any])?["dryRun"] as? Bool == true)
        #expect(sys.moves.isEmpty)
    }

    @Test func reportsWhenTheAppKeepsItsOwnSize() {
        let sys = FakeSystem()
        sys.minSize = (1800, 1000)
        let (a, _) = agent(sys)
        let data = call(a, "snap", ["position": .string("code")])["data"] as! [String: Any]
        #expect(data["clamped"] as? Bool == true)
        #expect((data["actual"] as? [String: Any])?["w"] as? Double == 1800)
    }

    @Test func refusesFullscreenAndMissingPermission() {
        let sys = FakeSystem()
        sys.all[0].fullscreen = true
        let (a, _) = agent(sys)
        #expect(((call(a, "snap", ["position": .string("code")])["error"]) as? [String: Any])?["code"] as? String == "WINDOW_FULLSCREEN")
        sys.trusted = false
        let e = call(a, "snap", ["position": .string("code")])["error"] as? [String: Any]
        #expect(e?["code"] as? String == "NO_ACCESSIBILITY")
        #expect((e?["hint"] as? String)?.contains("Accessibility") == true)
        #expect(sys.moves.isEmpty)
    }

    @Test func moveIsExactAndOneOff() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        let r = call(a, "move", ["x": .number(10), "y": .number(20), "w": .number(640), "h": .number(480), "display": .string("laptop")])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.moves.last?.1 == Rect(x: 10, y: 20, w: 640, h: 480))
        _ = call(a, "move", ["x": .number(0), "y": .number(0), "w": .number(100), "h": .number(100), "display": .string("main"), "area": .string("visible")])
        #expect(sys.moves.last?.1 == Rect(x: 0, y: 38, w: 100, h: 100))
        #expect(try! a.store.load() == { var c = Fixture.config(); c.schema = PanelerConfig.schemaURL; return c }())
    }

    @Test func captureCreatesThePositionAndNamesTheDisplay() throws {
        let sys = FakeSystem(displays: [Fixture.laptop, Fixture.studio, Fixture.twinA])
        sys.all.append(WindowInfo(id: 12, app: "Terminal", frame: Rect(x: 1612, y: 25, w: 900, h: 700)))
        sys.focused = 12
        let (a, _) = agent(sys)
        let r = call(a, "positions.capture", ["position": .string("Terminal"), "thisResolution": .bool(true)])
        #expect(r["ok"] as? Bool == true, "\(r)")
        let c = try a.store.load()
        let position = try #require(c.position("terminal"))
        #expect(position.name == "Terminal")
        #expect(position.frames == [FrameSpec(display: "dell-u2723qe", size: "1920x1080", x: 100, y: 25, w: 900, h: 700)])
        #expect(c.displays["dell-u2723qe"]?.match.vendor == 7789)
        // Snapping it back lands exactly there.
        sys.all[sys.all.count - 1].frame = Rect(x: 2000, y: 300, w: 100, h: 100)
        _ = call(a, "snap", ["position": .string("terminal")])
        #expect(sys.moves.last?.1 == Rect(x: 1612, y: 25, w: 900, h: 700))
    }

    @Test func captureReplacesTheSameSlotOrAppends() throws {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        sys.all[0].frame = Rect(x: -2500, y: -400, w: 1000, h: 1000)
        _ = call(a, "positions.capture", ["position": .string("code")])
        var frames = try a.store.load().position("code")!.frames
        #expect(frames.count == 2)
        #expect(frames[0] == FrameSpec(display: "studio", x: 60, y: 58, w: 1000, h: 1000))
        _ = call(a, "positions.capture", ["position": .string("code"), "append": .bool(true)])
        frames = try a.store.load().position("code")!.frames
        #expect(frames.count == 3)
    }

    @Test func positionEditing() throws {
        let (a, _) = agent()
        #expect(call(a, "positions.add", ["name": .string("Browser"), "shortcut": .string("cmd+ctrl+opt+3")])["ok"] as? Bool == true)
        #expect((call(a, "positions.add", ["name": .string("Browser")])["error"] as? [String: Any])?["code"] as? String == "POSITION_EXISTS")
        #expect(try a.store.load().position("browser")?.shortcut == "ctrl+opt+cmd+3")

        let taken = call(a, "positions.shortcut.set", ["position": .string("browser"), "shortcut": .string("ctrl+opt+cmd+1")])
        #expect((taken["error"] as? [String: Any])?["code"] as? String == "SHORTCUT_TAKEN")
        #expect((call(a, "positions.shortcut.set", ["position": .string("browser"), "shortcut": .string("opt+b")])["error"] as? [String: Any])?["code"] as? String == "BAD_SHORTCUT")

        _ = call(a, "positions.frame.set", ["position": .string("browser"), "display": .string("laptop"), "x": .number(0), "y": .number(0),
                                        "w": .number(756), "h": .number(982), "size": .string("1512X982")])
        #expect(try a.store.load().position("browser")?.frames.first?.size == "1512x982")
        let unknown = call(a, "positions.frame.set", ["position": .string("browser"), "display": .string("moon"), "x": .number(0), "y": .number(0), "w": .number(1), "h": .number(1)])
        #expect((unknown["error"] as? [String: Any])?["code"] as? String == "UNKNOWN_DISPLAY")

        _ = call(a, "positions.frame.remove", ["position": .string("browser"), "display": .string("laptop"), "size": .string("1512x982")])
        #expect(try a.store.load().position("browser")?.frames.isEmpty == true)

        _ = call(a, "positions.set", ["position": .string("browser"), "display": .string("studio"), "fallback": .string("scale")])
        #expect(try a.store.load().position("browser")?.display == "studio")
        _ = call(a, "positions.set", ["position": .string("browser"), "display": .string("none")])
        #expect(try a.store.load().position("browser")?.display == nil)

        _ = call(a, "positions.rename", ["position": .string("browser"), "name": .string("Web")])
        #expect(try a.store.load().position("browser")?.name == "Web")
        _ = call(a, "positions.shortcut.clear", ["position": .string("browser")])
        #expect(try a.store.load().position("browser")?.shortcut == nil)
        _ = call(a, "positions.remove", ["position": .string("browser")])
        #expect(try a.store.load().position("browser") == nil)
    }

    @Test func namingADisplayRenamesItEverywhere() throws {
        let (a, _) = agent()
        let r = call(a, "displays.name", ["display": .string("2"), "as": .string("desk")])
        #expect(r["ok"] as? Bool == true, "\(r)")
        #expect((r["data"] as? [String: Any])?["renamedFrom"] as? String == "studio")
        let c = try a.store.load()
        #expect(c.displays["studio"] == nil)
        #expect(c.displays["desk"]?.match.serial == 777)
        #expect(c.position("code")?.frames.first?.display == "desk")
        // And snapping still finds it.
        #expect(call(a, "snap", ["position": .string("code")])["ok"] as? Bool == true)
    }

    @Test func forgettingADisplayInUseNeedsForce() throws {
        let (a, _) = agent()
        #expect((call(a, "displays.forget", ["display": .string("studio")])["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        #expect(call(a, "displays.forget", ["display": .string("studio"), "force": .bool(true)])["ok"] as? Bool == true)
        let c = try a.store.load()
        #expect(c.displays["studio"] == nil)
        #expect(c.position("chat")?.frames.isEmpty == true)
    }

    @Test func displaysListShowsConnectedThenKnown() {
        let (a, _) = agent(FakeSystem(displays: [Fixture.laptop]))
        let list = call(a, "displays.list")["data"] as! [[String: Any]]
        #expect(list.map { $0["key"] as? String } == ["laptop", "studio"])
        #expect(list.map { $0["connected"] as? Bool } == [true, false])
        #expect(list[0]["pixels"] as? String == "3024x1964")
    }

    @Test func statusAndChecks() {
        let (a, _) = agent()
        let s = call(a, "status")["data"] as! [String: Any]
        #expect(s["accessibility"] as? Bool == true)
        #expect(s["positions"] as? Int == 2)
        let check = call(a, "config.check")["data"] as! [String: Any]
        #expect(check["ok"] as? Bool == true)
        let shortcuts = call(a, "shortcuts.check")["data"] as! [[String: Any]]
        #expect(shortcuts.count == 2)
    }

    @Test func handEditedBrokenFileIsReportedNotOverwritten() throws {
        let (a, home) = agent()
        let file = home.appendingPathComponent("paneler.json")
        try Data("{ not json".utf8).write(to: file)
        let r = call(a, "snap", ["position": .string("code")])
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_CONFIG")
        let w = call(a, "positions.add", ["name": .string("X")])
        #expect(w["ok"] as? Bool == false)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ not json")
        let check = call(a, "config.check")["data"] as! [String: Any]
        #expect(check["ok"] as? Bool == false)
    }

    @Test func syncFolderCopiesOrAdopts() throws {
        let (a, home) = agent()
        let synced = tempHome()
        let r = call(a, "sync.folder.set", ["path": .string(synced.path)])
        #expect((r["data"] as? [String: Any])?["copied"] as? Bool == true)
        #expect(FileManager.default.fileExists(atPath: synced.appendingPathComponent("paneler.json").path))
        #expect(a.locations.settings == synced)
        // A second Mac pointing at the same folder adopts what's there.
        let (b, _) = agent(config: PanelerConfig())
        let r2 = call(b, "sync.folder.set", ["path": .string(synced.path)])
        #expect((r2["data"] as? [String: Any])?["adopted"] as? Bool == true)
        #expect(try b.store.load().positions.count == 2)
        // The choice is this Mac's own (local.json), and survives a restart.
        #expect(Locations.resolve(environment: ["PANELER_HOME": home.path]).settings.standardizedFileURL == synced.standardizedFileURL)
        // Conflict copies show up.
        try Data("{}".utf8).write(to: synced.appendingPathComponent("paneler (1).json"))
        #expect((call(a, "sync.status")["data"] as? [String: Any])?["conflicts"] as? [String] == ["paneler (1).json"])
        // Reset goes back to the local folder.
        _ = call(a, "sync.folder.reset")
        #expect(a.locations.settings == a.locations.local)
    }
}

@Suite struct FrameIndexTests {
    @Test func setByIndexReplacesInPlace() throws {
        let (a, _) = agent()
        let r = call(a, "positions.frame.set", ["position": .string("code"), "index": .number(1), "display": .string("laptop"),
                                            "x": .number(1), "y": .number(2), "w": .number(3), "h": .number(4)])
        #expect(r["ok"] as? Bool == true)
        let frames = try a.store.load().position("code")!.frames
        #expect(frames.count == 2)
        #expect(frames[1] == FrameSpec(display: "laptop", x: 1, y: 2, w: 3, h: 4))
        let bad = call(a, "positions.frame.set", ["position": .string("code"), "index": .number(9), "display": .string("laptop"),
                                              "x": .number(1), "y": .number(2), "w": .number(3), "h": .number(4)])
        #expect(bad["ok"] as? Bool == false)
    }
}

/// Cases from the first review of PR 1.
@Suite struct ReviewTests {
    func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }

    @Test func aWindowIdOutOfRangeIsBadInputNotACrash() {
        let (a, _) = agent()
        for id in [-1.0, 5_000_000_000] {
            #expect(code(call(a, "snap", ["position": .string("code"), "window": .number(id)])) == "BAD_INPUT")
        }
        // A huge number where text belongs is text, not a crash.
        #expect(code(call(a, "positions.show", ["position": .number(1e20)])) == "UNKNOWN_POSITION")
    }

    @Test func snapDisplayTakesAnIdMainOrBuiltinAsWellAsAKey() {
        for ref in ["laptop", "1", "main", "builtin"] {
            let sys = FakeSystem()
            let (a, _) = agent(sys)
            let r = call(a, "snap", ["position": .string("code"), "display": .string(ref)])
            #expect(r["ok"] as? Bool == true, "\(ref): \(r)")
            #expect(sys.moves.last?.1 == Rect(x: 0, y: 38, w: 1200, h: 900), "\(ref)")
        }
        // A connected display with no key yet says how to name it.
        let sys = FakeSystem(displays: [Fixture.laptop, Fixture.studio, Fixture.twinA])
        let (a, _) = agent(sys)
        #expect(code(call(a, "snap", ["position": .string("code"), "display": .string("3")])) == "NO_FRAME_FOR_DISPLAY")
    }

    @Test func captureAsANewPositionNeverOverwritesOne() {
        let (a, _) = agent()
        #expect(code(call(a, "positions.capture", ["position": .string("code"), "name": .string("Code"), "new": .bool(true)])) == "POSITION_EXISTS")
        let positions = call(a, "positions.show", ["position": .string("code")])["data"] as! [String: Any]
        #expect((positions["frames"] as! [[String: Any]]).count == 2)
        #expect(call(a, "positions.capture", ["position": .string("notes"), "new": .bool(true)])["ok"] as? Bool == true)
    }

    @Test func loginAndInstallNeedTheApp() {
        let (a, _) = agent()
        #expect(code(call(a, "login.set", ["on": .bool(true)])) == "NOT_AVAILABLE")
        #expect(code(call(a, "login.set")) == "BAD_INPUT")
        #expect(code(call(a, "command.install")) == "NOT_AVAILABLE")
    }
}
