import Foundation
import Testing
@testable import PanelerCore

@Suite struct PresetsTests {
    @Test func everyReadyMadeShortcutParsesAndIsUnique() throws {
        var seen = Set<Shortcut>()
        for set in Presets.all {
            for p in set.positions {
                let s = try Shortcut(p.shortcut!)
                #expect(seen.insert(s).inserted, "\(s) used twice")
                #expect(Shortcut.systemShortcuts[s.description] == nil, "\(s) is a macOS shortcut")
            }
        }
        var config = PanelerConfig()
        config.positions = Presets.all.flatMap(\.positions)
        #expect(Validation.check(config).isEmpty, "\(Validation.check(config))")
    }

    @Test func percentFramesFitEveryDisplaysVisibleArea() throws {
        let (a, _) = agent()
        let out = call(a, "positions.presets.add", ["sets": .array([.string("halves")])])
        #expect(out["ok"] as? Bool == true, "\(out)")
        // The Safari window is on the laptop; its visible area is 0,38 1512x944.
        let snapped = call(a, "snap", ["position": .string("left-half"), "app": .string("Safari"), "dryRun": .bool(true)])
        let r = (snapped["data"] as! [String: Any])["requested"] as! [String: Double]
        #expect(r == ["x": 0, "y": 38, "w": 756, "h": 944])
        // On the studio, the same position measures the studio.
        let onStudio = call(a, "snap", ["position": .string("right-half"), "app": .string("Code"), "dryRun": .bool(true)])
        let s = (onStudio["data"] as! [String: Any])["requested"] as! [String: Double]
        #expect(s == ["x": -1280, "y": -425, "w": 1280, "h": 1407])
    }

    @Test func pressingLeftHalfAgainStepsThroughTwoThirdsAndAThird() throws {
        let display = Fixture.laptop
        let position = Presets.all[0].positions[0]
        var window = WindowInfo(id: 1, app: "x", frame: Rect(x: 400, y: 400, w: 300, h: 300))
        var widths: [Double] = []
        for _ in 0..<4 {
            let p = try PositionResolver.resolve(position: position, config: PanelerConfig(displays: Fixture.config().displays),
                                                 window: window, displays: [display])
            widths.append(p.target.w)
            window.frame = p.target
        }
        #expect(widths == [756, 1008, 504, 756])
    }

    @Test func aDisplaysOwnFrameWinsOverTheEveryDisplayFrame() throws {
        var p = Position(id: "x", name: "X", frames: [Presets.frame(0, 0, 50, 100)])
        p.frames.append(FrameSpec(display: "laptop", x: 10, y: 10, w: 500, h: 500))
        let placed = try PositionResolver.resolve(position: p, config: Fixture.config(),
                                                  window: WindowInfo(id: 1, app: "x", frame: Rect(x: 10, y: 10, w: 10, h: 10)),
                                                  displays: [Fixture.laptop])
        #expect(placed.target == Rect(x: 10, y: 10, w: 500, h: 500))
    }

    @Test func existingPositionsAndTakenShortcutsAreLeftAlone() {
        var config = Fixture.config()
        config.positions.append(Position(id: "maximize", name: "Big"))
        config.positions[0].shortcut = "ctrl+opt+c"
        let (a, _) = agent(config: config)
        let out = call(a, "positions.presets.add", ["sets": .string("maximize")])
        let d = out["data"] as! [String: Any]
        #expect((d["skipped"] as! [[String: Any]]).map { $0["id"] as! String } == ["maximize"])
        #expect((d["notes"] as! [String]).first?.contains("Code") == true)
        let center = (try! a.store.load()).position("center")!
        #expect(center.shortcut == nil)
    }

    @Test func unknownSetIsAClearError() {
        let (a, _) = agent()
        let out = call(a, "positions.presets.add", ["sets": .string("ninths")])
        #expect(((out["error"] as! [String: Any])["hint"] as! String).contains("halves"))
    }

    @Test func listSaysWhatIsAlreadyAdded() {
        let (a, _) = agent()
        _ = call(a, "positions.presets.add", ["sets": .string("quarters")])
        let sets = call(a, "positions.presets.list")["data"] as! [[String: Any]]
        #expect(sets.first { $0["id"] as? String == "quarters" }?["added"] as? Int == 4)
        #expect(sets.first { $0["id"] as? String == "thirds" }?["added"] as? Int == 0)
    }

    @Test func percentOutOfRangeIsInvalid() {
        var config = PanelerConfig()
        config.positions = [Position(id: "x", name: "X", frames: [Presets.frame(0, 0, 150, 100)])]
        #expect(Validation.check(config).contains { $0.path.hasSuffix(".w") && $0.severity == .error })
    }

    @Test func frameSetAcceptsEveryDisplay() {
        let (a, _) = agent()
        let out = call(a, "positions.frame.set", ["position": .string("chat"), "display": .string("*"), "x": .number(0), "y": .number(0),
                                                  "w": .number(50), "h": .number(100), "unit": .string("percent")])
        #expect(out["ok"] as? Bool == true, "\(out)")
    }

    @Test func placesAreWhatSnappingDoes() {
        let config = Fixture.config()
        let code = config.position("code")!
        let studio = PositionResolver.places(of: code, config: config, on: Fixture.studio, displays: [Fixture.laptop, Fixture.studio])
        #expect(studio.places == [Rect(x: -2560, y: -458, w: 1700, h: 1440)] && !studio.scaled)
        let chat = config.position("chat")!
        #expect(PositionResolver.places(of: chat, config: config, on: Fixture.laptop, displays: [Fixture.laptop, Fixture.studio]).places.isEmpty)
        let half = Presets.all[0].positions[0]
        let unnamed = PositionResolver.places(of: half, config: config, on: Fixture.twinA, displays: [Fixture.laptop, Fixture.twinA])
        #expect(unnamed.places.count == 3 && unnamed.places[0].w == 960)
    }

    @Test func readyMadePositionsWorkOnADisplayPanelerHasNoNameFor() throws {
        let half = Presets.all[0].positions[0]
        let p = try PositionResolver.resolve(position: half, config: PanelerConfig(), window: WindowInfo(id: 1, app: "x", frame: Rect(x: 1600, y: 100, w: 300, h: 300)),
                                             displays: [Fixture.laptop, Fixture.twinA])
        #expect(p.target == Rect(x: 1512, y: 0, w: 960, h: 1080) && p.display == "*")
    }
}
