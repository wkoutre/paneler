import Foundation
import Testing
@testable import PanelerCore

/// Snap animation: the settings, the plan for one glide, and its frames.
@Suite struct AnimationTests {
    let on = AnimationSettings(enabled: true)

    @Test func offByDefaultAndLeftOutOfTheFile() throws {
        let config = Fixture.config()
        #expect(!config.animation.isEnabled)
        #expect(config.animation.effectiveDuration == 200)
        #expect(config.animation.effectiveEasing == .easeOut)
        let written = try JSONSerialization.jsonObject(with: Files.encoder.encode(config)) as! [String: Any]
        #expect(written["animation"] == nil)
    }

    @Test func roundTripsThroughTheFile() throws {
        var config = Fixture.config()
        config.animation = AnimationSettings(enabled: true, duration: 300, easing: .snappy)
        let data = try Files.encoder.encode(config)
        let back = try JSONDecoder().decode(PanelerConfig.self, from: data)
        #expect(back.animation == config.animation)
        let written = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let animation = written["animation"] as? [String: Any]
        #expect(animation?["enabled"] as? Bool == true)
        #expect(animation?["duration"] as? Int == 300)
        #expect(animation?["easing"] as? String == "snappy")
    }

    @Test func everyEasingStartsAtRestEndsInPlaceAndNeverOvershoots() {
        for e in Easing.allCases {
            #expect(e.value(0) == 0, "\(e)")
            #expect(abs(e.value(1) - 1) < 1e-12, "\(e)")
            var last = 0.0
            for i in 1...100 {
                let v = e.value(Double(i) / 100)
                #expect(v >= last && v <= 1, "\(e) at \(i)")
                last = v
            }
            // Clamped outside 0...1, so a late frame lands exactly.
            #expect(e.value(-1) == 0 && e.value(2) == 1)
        }
        // Ease out and snappy are past halfway at the halfway mark, linear is at it.
        #expect(Easing.easeOut.value(0.5) > 0.8)
        #expect(Easing.snappy.value(0.5) > Easing.easeOut.value(0.5))
        #expect(Easing.easeInOut.value(0.5) == 0.5)
        #expect(Easing.linear.value(0.25) == 0.25)
    }

    @Test func planGlidesOnlyWhenOnAndTheWindowReallyMoves() {
        let from = Rect(x: 100, y: 100, w: 800, h: 600)
        let to = Rect(x: 0, y: 38, w: 756, h: 944)
        let displays = [Fixture.laptop, Fixture.studio]
        #expect(SnapAnimation.plan(AnimationSettings(), from: from, to: to, displays: displays) == nil)
        let a = SnapAnimation.plan(on, from: from, to: to, displays: displays)
        #expect(a == SnapAnimation(from: from, to: to, duration: 0.2, easing: .easeOut))
        // A point or so is over before a frame could show it.
        #expect(SnapAnimation.plan(on, from: from, to: Rect(x: 101, y: 101, w: 800, h: 599), displays: displays) == nil)
        #expect(SnapAnimation.plan(on, from: from, to: Rect(x: 100, y: 100, w: 802, h: 600), displays: displays) != nil)
        let slow = AnimationSettings(enabled: true, duration: 450, easing: .linear)
        #expect(SnapAnimation.plan(slow, from: from, to: to, displays: displays)?.duration == 0.45)
        #expect(SnapAnimation.plan(slow, from: from, to: to, displays: displays)?.easing == .linear)
    }

    @Test func aMoveToAnotherDisplayJumps() {
        let onLaptop = Rect(x: 100, y: 100, w: 800, h: 600)
        let onStudio = Rect(x: -2560, y: -425, w: 1280, h: 1407)
        #expect(SnapAnimation.plan(on, from: onLaptop, to: onStudio, displays: [Fixture.laptop, Fixture.studio]) == nil)
    }

    @Test func framesFollowTheEasingInWholePoints() {
        let a = SnapAnimation(from: Rect(x: 0, y: 0, w: 100, h: 100), to: Rect(x: 1001, y: 0, w: 301, h: 100),
                              duration: 0.2, easing: .linear)
        #expect(a.frame(at: 0) == a.from)
        #expect(a.frame(at: 0.1) == Rect(x: 501, y: 0, w: 201, h: 100))
        #expect(a.frame(at: 0.2) == a.to)
        // A frame that comes late lands in place, never past it.
        #expect(a.frame(at: 0.5) == a.to)
        let instant = SnapAnimation(from: a.from, to: a.to, duration: 0, easing: .easeOut)
        #expect(instant.frame(at: 0) == a.to)
    }

    @Test func writesOnlyWhatChangesAndShrinksBeforeMoving() {
        let r = Rect(x: 100, y: 100, w: 800, h: 600)
        #expect(SnapAnimation.writes(from: r, to: r).isEmpty)
        #expect(SnapAnimation.writes(from: r, to: Rect(x: 50, y: 100, w: 800, h: 600)) == [.position])
        #expect(SnapAnimation.writes(from: r, to: Rect(x: 100, y: 100, w: 900, h: 600)) == [.size])
        // Growing: move first, so the far edge never pokes out.
        #expect(SnapAnimation.writes(from: r, to: Rect(x: 50, y: 100, w: 900, h: 600)) == [.position, .size])
        // Shrinking on either axis: size first, so the bigger window never sits at the smaller one's place.
        #expect(SnapAnimation.writes(from: r, to: Rect(x: 150, y: 100, w: 700, h: 600)) == [.size, .position])
        #expect(SnapAnimation.writes(from: r, to: Rect(x: 50, y: 100, w: 900, h: 500)) == [.size, .position])
    }

    @Test func snapAndMoveAskForTheGlideWhenOn() throws {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        // Off: no animation asked for.
        var r = call(a, "snap", ["position": .string("chat"), "app": .string("Code")])
        #expect((r["data"] as? [String: Any])?["animated"] as? Bool == false)
        #expect(sys.animations.last! == nil)

        #expect(call(a, "animation.set", ["enabled": .bool(true), "duration": .number(250), "easing": .string("ease-in-out")])["ok"] as? Bool == true)
        let before = sys.all[0].frame
        r = call(a, "snap", ["position": .string("code"), "app": .string("Code")])
        #expect((r["data"] as? [String: Any])?["animated"] as? Bool == true)
        #expect(sys.animations.last! == SnapAnimation(from: before, to: Rect(x: -2560, y: -458, w: 1700, h: 1440),
                                                       duration: 0.25, easing: .easeInOut))
        // To another display: it jumps.
        r = call(a, "move", ["display": .string("laptop"), "app": .string("Code")])
        #expect(r["ok"] as? Bool == true, "\(r)")
        #expect(sys.animations.last! == nil)
        // A dry run asks for nothing.
        _ = call(a, "snap", ["position": .string("chat"), "app": .string("Code"), "dryRun": .bool(true)])
        #expect(sys.animations.count == 3)
    }

    @Test func setChecksAndStoresOnlyWhatDiffersFromTheDefault() throws {
        let (a, _) = agent()
        func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }
        #expect(code(call(a, "animation.set")) == "BAD_INPUT")
        #expect(code(call(a, "animation.set", ["duration": .number(20)])) == "BAD_INPUT")
        #expect(code(call(a, "animation.set", ["duration": .number(2000)])) == "BAD_INPUT")
        #expect(code(call(a, "animation.set", ["duration": .number(150.5)])) == "BAD_INPUT")
        #expect(code(call(a, "animation.set", ["easing": .string("bounce")])) == "BAD_INPUT")

        var r = call(a, "animation.set", ["enabled": .bool(true), "duration": .number(400), "easing": .string("linear")])
        let data = r["data"] as? [String: Any]
        #expect(data?["enabled"] as? Bool == true)
        #expect(data?["duration"] as? Int == 400)
        #expect(data?["easing"] as? String == "linear")
        r = call(a, "animation.set", ["enabled": .bool(false), "duration": .number(200), "easing": .string("ease-out")])
        #expect((r["data"] as? [String: Any])?.isEmpty == true)
        #expect(try a.store.load().animation.isDefault)

        let status = call(a, "animation.status")["data"] as! [String: Any]
        #expect(status["enabled"] as? Bool == false)
        #expect(status["duration"] as? Int == 200)
        #expect(status["easing"] as? String == "ease-out")
        #expect((status["easings"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == Easing.allCases.map(\.rawValue))
    }

    @Test func aHandEditedDurationIsHeldToTheRangeAndWarned() {
        var config = Fixture.config()
        config.animation = AnimationSettings(enabled: true, duration: 9000)
        #expect(config.animation.effectiveDuration == 1000)
        config.animation.duration = 1
        #expect(config.animation.effectiveDuration == 50)
        #expect(Validation.check(config).contains { $0.path == "animation.duration" && $0.severity == .warning })
    }

    @Test func statusSaysWhenReduceMotionStopsIt() throws {
        struct ReducedHost: AgentHost {
            var version: String { "test" }
            func shortcutProblems() -> [String: String] { [:] }
            func preview(_ placement: Placement) throws {}
            func configChanged() {}
            func openAtLogin(_ set: Bool?) throws -> Bool { false }
            func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
            func reduceMotion() -> Bool? { true }
        }
        let a = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]), host: ReducedHost())
        _ = call(a, "animation.set", ["enabled": .bool(true)])
        let status = call(a, "animation.status")["data"] as! [String: Any]
        #expect(status["reduceMotion"] as? Bool == true)
        #expect((status["notes"] as? [String])?.first?.contains("Reduce Motion") == true)
    }
}
