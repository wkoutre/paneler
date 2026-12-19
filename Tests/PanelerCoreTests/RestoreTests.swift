import Foundation
import Testing
@testable import PanelerCore

/// A snapped window gets back the frame it had before: `windows.restore`, and
/// with a grab point what dragging it away does. Window 10 starts at
/// (-2000, 0, 800 × 600) on the studio; "code" snaps it to the studio's
/// left 1700 × 1440.
@Suite struct RestoreTests {
    let original = Rect(x: -2000, y: 0, w: 800, h: 600)
    let snapped = Rect(x: -2560, y: -458, w: 1700, h: 1440)

    func data(_ r: [String: Any]) -> [String: Any] { r["data"] as? [String: Any] ?? [:] }
    func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }

    @Test func restorePutsBackTheFrameFromBeforeTheSnap() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        #expect(call(a, "snap", ["position": .string("code")])["ok"] as? Bool == true)
        #expect(sys.all[0].frame == snapped)
        #expect(a.snaps.has(10) && !a.snaps.has(11))

        let r = call(a, "windows.restore", ["window": .number(10)])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.all[0].frame == original)
        #expect(data(r)["clamped"] as? Bool == false)

        // Restored: it's no longer snapped.
        #expect(!a.snaps.has(10))
        #expect(code(call(a, "windows.restore", ["window": .number(10)])) == "NOT_SNAPPED")
    }

    @Test func snappingAgainKeepsTheFrameFromBeforeTheFirstSnap() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        _ = call(a, "snap", ["position": .string("chat")])
        #expect(sys.all[0].frame.w == 860)
        _ = call(a, "windows.restore", [:])
        #expect(sys.all[0].frame == original)
    }

    @Test func aWindowResizedSinceItsSnapIsNoLongerSnapped() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        sys.all[0].frame.w -= 100
        let r = call(a, "windows.restore", ["window": .number(10)])
        #expect(code(r) == "NOT_SNAPPED")
        #expect(sys.all[0].frame.w == 1600)
        // And snapping it from there remembers the new size.
        _ = call(a, "snap", ["position": .string("chat")])
        _ = call(a, "windows.restore", [:])
        #expect(sys.all[0].frame.w == 1600)
    }

    @Test func aWindowPanelerNeverSnappedIsNotSnapped() {
        let (a, _) = agent(FakeSystem())
        let r = call(a, "windows.restore", ["window": .number(11)])
        #expect(code(r) == "NOT_SNAPPED")
    }

    @Test func aDropIsRestoredToo() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "zones.drop", ["x": .number(-2559), "y": .number(500), "window": .number(10)])
        #expect(sys.all[0].frame == Rect(x: -2560, y: -425, w: 1280, h: 1407))
        _ = call(a, "windows.restore", ["window": .number(10)])
        #expect(sys.all[0].frame == original)
    }

    @Test func aGrabPointKeepsItsPlaceAndOnlyTheSizeComesBack() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        // The drag has already carried the window 30 right and 20 down; the
        // pointer holds it half way across its title bar.
        sys.all[0].frame.x += 30
        sys.all[0].frame.y += 20
        let r = call(a, "windows.restore", ["window": .number(10), "grabX": .number(850), "grabY": .number(12)])
        #expect(r["ok"] as? Bool == true)
        // Half way across 800 is 400 from the left: the pointer (at -2560 + 30
        // + 850) stays on it.
        #expect(sys.all[0].frame == Rect(x: -2560 + 30 + 850 - 400, y: -458 + 20, w: 800, h: 600))
        // A drag never glides.
        #expect(sys.moves.count == 2)
    }

    @Test func aHeldWindowGoesUnderThePointerNotWhereAccessibilityLags() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        // Accessibility still reports the snapped frame, but the drag has
        // carried the pointer (holding 850, 12 of the window) 11 right and 7
        // down: the window goes under the pointer, not back where it was.
        sys.pointerAt = ScreenPoint(x: -2560 + 850 + 11, y: -458 + 12 + 7)
        let r = call(a, "windows.restore", ["window": .number(10), "grabX": .number(850), "grabY": .number(12),
                                            "held": .bool(true)])
        #expect(r["ok"] as? Bool == true)
        #expect(sys.all[0].frame == Rect(x: -2560 + 850 + 11 - 400, y: -458 + 7, w: 800, h: 600))
    }

    @Test func aHeldWindowsPlaceIsReadAfterItsResize() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        sys.pointerAt = ScreenPoint(x: -2560 + 850, y: -458 + 12)
        // The pointer moves on 6 right and 4 down while the app resizes.
        sys.afterResize = { sys.pointerAt = ScreenPoint(x: -2560 + 850 + 6, y: -458 + 12 + 4) }
        let r = call(a, "windows.restore", ["window": .number(10), "grabX": .number(850), "grabY": .number(12),
                                            "held": .bool(true)])
        #expect(r["ok"] as? Bool == true)
        let placed = Rect(x: -2560 + 850 + 6 - 400, y: -458 + 4, w: 800, h: 600)
        #expect(sys.all[0].frame == placed)
        let requested = data(r)["requested"] as? [String: Any]
        #expect(requested?["x"] as? Double == placed.x && requested?["y"] as? Double == placed.y)
        #expect(data(r)["clamped"] as? Bool == false)
        #expect(!a.snaps.has(10))
    }

    @Test func heldNeedsAGrabPoint() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        #expect(code(call(a, "windows.restore", ["held": .bool(true)])) == "BAD_INPUT")
        #expect(sys.all[0].frame == snapped)
    }

    @Test func aGrabNeedsBothCoordinates() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        #expect(code(call(a, "windows.restore", ["grabX": .number(10)])) == "BAD_INPUT")
        #expect(sys.all[0].frame == snapped)
    }

    @Test func dryRunMovesNothingAndForgetsNothing() {
        let sys = FakeSystem()
        let (a, _) = agent(sys)
        _ = call(a, "snap", ["position": .string("code")])
        let r = call(a, "windows.restore", ["dryRun": .bool(true)])
        #expect(data(r)["dryRun"] as? Bool == true)
        #expect(sys.all[0].frame == snapped)
        _ = call(a, "windows.restore", [:])
        #expect(sys.all[0].frame == original)
    }

    @Test func restoreGlidesWhenAnimationIsOnButNotWhileDragged() {
        let sys = FakeSystem()
        var config = Fixture.config()
        config.animation = AnimationSettings(enabled: true)
        let (a, _) = agent(sys, config: config)
        _ = call(a, "snap", ["position": .string("code")])
        _ = call(a, "windows.restore", [:])
        #expect(sys.animations.last! != nil)
        _ = call(a, "snap", ["position": .string("code")])
        _ = call(a, "windows.restore", ["grabX": .number(10), "grabY": .number(10)])
        #expect(sys.animations.last! == nil)
    }

    @Test func restoreOnDragIsOnByDefaultAndCanBeTurnedOff() {
        let (a, home) = agent(FakeSystem())
        #expect(data(call(a, "zones.status"))["restore"] as? Bool == true)
        #expect(call(a, "zones.set", ["restore": .bool(false)])["ok"] as? Bool == true)
        #expect(data(call(a, "zones.status"))["restore"] as? Bool == false)
        let file = try! String(contentsOf: home.appendingPathComponent("paneler.json"), encoding: .utf8)
        #expect(file.contains("\"restore\" : false"))
        var settings = try! a.store.load().zones
        #expect(settings.watchesDrags)
        settings.enabled = false
        #expect(!settings.watchesDrags)

        // On is the default, so it leaves paneler.json again.
        _ = call(a, "zones.set", ["restore": .bool(true)])
        #expect(try! a.store.load().zones.restore == nil)
    }

    // MARK: SnapMemory

    @Test func aMoveThatKeepsTheSizeHasNothingToPutBack() {
        let m = SnapMemory()
        m.snapped(1, from: Rect(x: 0, y: 0, w: 500, h: 400), to: Rect(x: 300, y: 0, w: 500, h: 400))
        #expect(m.entry(1, now: Rect(x: 300, y: 0, w: 500, h: 400)) == nil)
        // An unknown id (0) is never remembered.
        m.snapped(0, from: Rect(x: 0, y: 0, w: 500, h: 400), to: Rect(x: 0, y: 0, w: 900, h: 400))
        #expect(m.entry(0, now: Rect(x: 0, y: 0, w: 900, h: 400)) == nil)
    }

    @Test func memoryKeepsTheNewestWindows() {
        let m = SnapMemory()
        for id in 1...UInt32(SnapMemory.limit + 5) {
            m.snapped(id, from: Rect(x: 0, y: 0, w: 500, h: 400), to: Rect(x: 0, y: 0, w: 900, h: 400))
        }
        #expect(m.entry(1, now: Rect(x: 0, y: 0, w: 900, h: 400)) == nil)
        #expect(m.entry(UInt32(SnapMemory.limit + 5), now: Rect(x: 0, y: 0, w: 900, h: 400)) != nil)
    }

    @Test func aGrabBelowTheRestoredHeightStaysInsideIt() {
        // Held 500 down a window that goes back to 300 tall: the pointer ends up on its bottom edge.
        let r = SnapMemory.restored(Rect(x: 0, y: 0, w: 400, h: 300), now: Rect(x: 100, y: 100, w: 800, h: 900),
                                    grab: ScreenPoint(x: 800, y: 500))
        #expect(r == Rect(x: 100 + 800 - 400, y: 100 + 500 - 299, w: 400, h: 300))
    }
}
