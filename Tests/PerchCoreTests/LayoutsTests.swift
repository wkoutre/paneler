import Foundation
import Testing
@testable import PerchCore

@Suite struct LayoutsTests {
    /// Browser on the left of the studio, Messages on the right of the laptop,
    /// two Code windows, and Perch's own Settings window.
    func desk() -> FakeSystem {
        FakeSystem(windows: [
            WindowInfo(id: 1, app: "Safari", bundleID: "com.apple.Safari", title: "Home",
                       frame: Rect(x: -2560, y: -458, w: 1280, h: 1440), desktop: 1),
            WindowInfo(id: 2, app: "Messages", bundleID: "com.apple.MobileSMS", title: "Messages",
                       frame: Rect(x: 756, y: 38, w: 756, h: 944), desktop: 1),
            WindowInfo(id: 3, app: "Code", bundleID: "com.microsoft.VSCode", title: "perch",
                       frame: Rect(x: -1280, y: -458, w: 1280, h: 720)),
            WindowInfo(id: 4, app: "Code", bundleID: "com.microsoft.VSCode", title: "betterlink",
                       frame: Rect(x: -1280, y: 262, w: 1280, h: 720)),
            WindowInfo(id: 5, app: "Perch", bundleID: "com.wkoutre.perch", title: "Perch Settings",
                       frame: Rect(x: 100, y: 100, w: 600, h: 400)),
            WindowInfo(id: 6, app: "Notes", bundleID: "com.apple.Notes", title: "Notes",
                       frame: Rect(x: 0, y: 0, w: 500, h: 500), minimized: true),
        ])
    }

    func data(_ out: [String: Any]) -> [String: Any] {
        #expect(out["ok"] as? Bool == true, "\(out)")
        return out["data"] as? [String: Any] ?? [:]
    }

    @Test func savesEveryVisibleWindowExceptPerchAndMinimizedOnes() throws {
        let (a, _) = agent(desk())
        let saved = data(call(a, "layouts.save", ["layout": .string("Desk"), "shortcut": .string("ctrl+opt+cmd+l")]))
        #expect(saved["created"] as? Bool == true)
        let layout = try #require(try a.store.load().layout("desk"))
        #expect(layout.name == "Desk")
        #expect(layout.shortcut == "ctrl+opt+cmd+l")
        #expect(layout.screens == ["laptop", "studio"])
        #expect(layout.windows.map(\.app) == ["com.apple.Safari", "com.apple.MobileSMS", "com.microsoft.VSCode", "com.microsoft.VSCode"])
        // Measured from each display's top-left corner.
        #expect(layout.windows[0] == LayoutWindow(app: "com.apple.Safari", appName: "Safari", title: "Home", display: "studio",
                                                  x: 0, y: 0, w: 1280, h: 1440, size: "2560x1440", desktop: 1))
        #expect(layout.windows[1].display == "laptop")
        #expect(layout.windows[1].x == 756)
        let skipped = saved["skipped"] as! [[String: Any]]
        #expect(skipped.map { $0["reason"] as? String } == ["minimized"])
    }

    @Test func applyPutsEachWindowBackMatchingTitlesFirst() throws {
        let system = desk()
        let (a, _) = agent(system)
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        // Everything got moved around, and the Code windows swapped order.
        for i in system.all.indices { system.all[i].frame = Rect(x: 10, y: 10, w: 400, h: 300) }
        system.all.swapAt(2, 3)
        let applied = data(call(a, "layouts.apply", ["layout": .string("desk")]))
        #expect((applied["missing"] as! [Any]).isEmpty, "\(applied)")
        func frame(_ id: UInt32) -> Rect { system.all.first { $0.id == id }!.frame }
        #expect(frame(1) == Rect(x: -2560, y: -458, w: 1280, h: 1440))
        #expect(frame(2) == Rect(x: 756, y: 38, w: 756, h: 944))
        #expect(frame(3) == Rect(x: -1280, y: -458, w: 1280, h: 720))
        #expect(frame(4) == Rect(x: -1280, y: 262, w: 1280, h: 720))
        // Perch's own window stays where it is.
        #expect(frame(5) == Rect(x: 10, y: 10, w: 400, h: 300))
    }

    @Test func aRenamedWindowStillGoesToItsAppsPlace() throws {
        let system = desk()
        let (a, _) = agent(system)
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        system.all[0].title = "Another page"
        system.all[0].frame = Rect(x: 0, y: 0, w: 300, h: 300)
        _ = data(call(a, "layouts.apply", ["layout": .string("desk")]))
        #expect(system.all[0].frame == Rect(x: -2560, y: -458, w: 1280, h: 1440))
    }

    @Test func windowsGoToTheEntrySavedOnTheirDesktop() {
        let saved = [
            LayoutWindow(app: "com.apple.Safari", title: "A", display: "studio", x: 0, y: 0, w: 10, h: 10, desktop: 1),
            LayoutWindow(app: "com.apple.Safari", title: "B", display: "studio", x: 50, y: 0, w: 10, h: 10, desktop: 2),
        ]
        // On Desktop 2 now: its Safari window has another title, and should
        // take Desktop 2's place, not the first entry's.
        let live = [WindowInfo(id: 9, app: "Safari", bundleID: "com.apple.Safari", title: "C", frame: Rect(x: 0, y: 0, w: 5, h: 5), desktop: 2)]
        #expect(Agent.match(saved, to: live) == [1: live[0]])
    }

    @Test func reportsAppsThatArentOpenAndTheirDesktop() throws {
        let system = desk()
        let (a, _) = agent(system)
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        system.all.removeAll { $0.app == "Messages" }
        let applied = data(call(a, "layouts.apply", ["layout": .string("desk")]))
        let missing = applied["missing"] as! [[String: Any]]
        #expect(missing.count == 1)
        #expect(missing[0]["app"] as? String == "Messages")
        #expect(missing[0]["reason"] as? String == "notRunning")
        #expect(missing[0]["desktop"] as? Int == 1)
        #expect((missing[0]["message"] as? String)?.contains("Desktop 1") == true)
        #expect((applied["moved"] as! [Any]).count == 3)
    }

    @Test func windowsOnADisplayThatIsGoneAreReported() throws {
        let system = desk()
        let (a, _) = agent(system)
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        system.screens = [Fixture.laptop]
        let applied = data(call(a, "layouts.apply", ["layout": .string("desk"), "dryRun": .bool(true)]))
        let reasons = (applied["missing"] as! [[String: Any]]).map { $0["reason"] as! String }
        #expect(reasons == ["displayNotConnected", "displayNotConnected", "displayNotConnected"])
        #expect(applied["dryRun"] as? Bool == true)
    }

    @Test func aNewResolutionKeepsTheSameShareOfTheScreen() {
        let saved = LayoutWindow(app: "a", display: "studio", x: 1280, y: 0, w: 1280, h: 1440, size: "2560x1440")
        var studio = Fixture.studio
        studio.frame = Rect(x: -1920, y: -100, w: 1920, h: 1080)
        #expect(Agent.target(saved, on: studio) == Rect(x: -960, y: -100, w: 960, h: 1080))
    }

    @Test func shortcutsAreUniqueAcrossPositionsAndLayouts() throws {
        let (a, _) = agent(desk())
        // ctrl+opt+cmd+1 is the Code position's.
        let taken = call(a, "layouts.save", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+cmd+1")])
        #expect((taken["error"] as? [String: Any])?["code"] as? String == "SHORTCUT_TAKEN")
        _ = data(call(a, "layouts.save", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+cmd+l")]))
        let other = call(a, "positions.shortcut.set", ["position": .string("chat"), "shortcut": .string("ctrl+opt+cmd+l")])
        let error = other["error"] as? [String: Any]
        #expect(error?["code"] as? String == "SHORTCUT_TAKEN")
        #expect((error?["hint"] as? String)?.contains("perch layouts shortcut clear desk") == true)
        var config = try a.store.load()
        config.layouts[0].shortcut = "ctrl+opt+cmd+2"
        #expect(Validation.check(config).contains { $0.path == "layouts[desk].shortcut" && $0.severity == .error })
    }

    @Test func autoPicksTheLayoutForTheDisplaysConnectedNow() throws {
        let system = desk()
        let (a, _) = agent(system)
        _ = data(call(a, "layouts.save", ["layout": .string("desk"), "auto": .bool(true)]))
        #expect(try a.autoLayout()?.id == "desk")
        system.screens = [Fixture.laptop]
        #expect(try a.autoLayout() == nil)
        _ = data(call(a, "layouts.save", ["layout": .string("travel"), "auto": .bool(true)]))
        #expect(try a.autoLayout()?.id == "travel")
        _ = data(call(a, "layouts.auto", ["layout": .string("travel"), "on": .bool(false)]))
        #expect(try a.autoLayout() == nil)
    }

    @Test func editsRenameForgetAndRemove() throws {
        let (a, _) = agent(desk())
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        _ = data(call(a, "layouts.rename", ["layout": .string("desk"), "name": .string("Desk at home")]))
        let forgot = data(call(a, "layouts.forget", ["layout": .string("Desk at home"), "app": .string("Code")]))
        #expect(forgot["apps"] as? [String] == ["Safari", "Messages"])
        _ = data(call(a, "layouts.shortcut.set", ["layout": .string("desk"), "shortcut": .string("ctrl+opt+cmd+9")]))
        _ = data(call(a, "layouts.shortcut.clear", ["layout": .string("desk")]))
        #expect(try a.store.load().layouts[0].shortcut == nil)
        _ = data(call(a, "layouts.remove", ["layout": .string("desk")]))
        #expect(try a.store.load().layouts.isEmpty)
        let gone = call(a, "layouts.show", ["layout": .string("desk")])
        #expect((gone["error"] as? [String: Any])?["code"] as? String == "UNKNOWN_LAYOUT")
    }

    @Test func renamingAndForgettingADisplayReachesLayouts() throws {
        let (a, _) = agent(desk())
        _ = data(call(a, "layouts.save", ["layout": .string("desk")]))
        _ = data(call(a, "displays.name", ["display": .string("studio"), "as": .string("big")]))
        var layout = try a.store.load().layouts[0]
        #expect(layout.screens == ["big", "laptop"])
        #expect(layout.windows[0].display == "big")
        let refused = call(a, "displays.forget", ["display": .string("big")])
        #expect((refused["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        _ = data(call(a, "displays.forget", ["display": .string("big"), "force": .bool(true)]))
        layout = try a.store.load().layouts[0]
        #expect(layout.screens == ["laptop"])
        #expect(layout.windows.map(\.display) == ["laptop"])
        #expect(Validation.check(try a.store.load()).filter { $0.severity == .error }.isEmpty)
    }

    @Test func filesWithoutLayoutsDontGainTheKey() throws {
        let text = String(decoding: try Files.encoder.encode(Fixture.config()), as: UTF8.self)
        #expect(!text.contains("layouts"))
    }
}
