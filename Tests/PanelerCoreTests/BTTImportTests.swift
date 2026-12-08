import Foundation
import Testing
@testable import PanelerCore

/// BetterTouchTool triggers as its exports and `get_triggers` write them
/// (docs.folivora.ai trigger and action JSON references).
enum BTT {
    static let ctrlOptCmd = 262_144 + 524_288 + 1_048_576

    static func key(_ code: Int, _ mods: Int = ctrlOptCmd, name: String? = nil, actions: [[String: Any]]) -> [String: Any] {
        var t: [String: Any] = [
            "BTTTriggerType": 0, "BTTTriggerClass": "BTTTriggerTypeKeyboardShortcut",
            "BTTShortcutKeyCode": code, "BTTShortcutModifierKeys": mods, "BTTEnabled": 1, "BTTEnabled2": 1,
            "BTTActionsToExecute": actions,
        ]
        if let name { t["BTTTriggerName"] = name }
        return t
    }

    static func specific(_ rect: String) -> [String: Any] {
        ["BTTPredefinedActionType": 446, "BTTGenericActionConfig": rect]
    }

    static func custom(_ config: [String: Any], name: String? = nil) -> [String: Any] {
        let json = String(data: try! JSONSerialization.data(withJSONObject: config), encoding: .utf8)!
        var a: [String: Any] = ["BTTPredefinedActionType": 251, "BTTActionMoveResizeConfig": json]
        if let name { a["BTTActionMoveResizeName"] = name }
        return a
    }

    static func preset(_ triggers: [[String: Any]], app: String = "BT.G") -> String {
        let p: [String: Any] = ["BTTPresetName": "Default", "BTTPresetContent": [["BTTAppBundleIdentifier": app, "BTTTriggers": triggers]]]
        return String(data: try! JSONSerialization.data(withJSONObject: p), encoding: .utf8)!
    }

    /// The docs' "Left half" example.
    static var leftHalf: [String: Any] { [
        "BTTMoveResizeVersion": 3, "BTTActiveOrHoveredWindow": 0, "BTTScreensToMove": 0, "BTTOriginDisplay": 1,
        "BTTDirectionToMove": 0, "BTTChangeXOrigin": 1, "BTTChangeYOrigin": 1, "BTTOriginToUse": 1, "BTTScreenOrigin": 1,
        "BTTChangeXOriginRelative": 0, "BTTChangeYOriginRelative": 0, "BTTNewXAbsolute": 0, "BTTNewYAbsolute": 0,
        "BTTChangeWindowWidth": 1, "BTTChangeWidthRelative": 1, "BTTNewWindowWidthRelative": 50,
        "BTTNewWindowWidthAbsoluteAddition": 0, "BTTChangeWindowHeight": 1, "BTTChangeHeightRelative": 2,
        "BTTFillBottom": 1, "BTTUseVisibleFrame": 1, "BTTCareForStageManager": 0,
    ] }

    /// The docs' "Thirds cycle" grid example.
    static var thirds: [String: Any] { [
        "BTTMoveResizeVersion": 3, "BTTActiveOrHoveredWindow": 0, "BTTScreensToMove": 0, "BTTOriginDisplay": 1,
        "BTTPlacementMode": 1, "BTTGridColumns": 3, "BTTGridRows": 1, "BTTGridColumn": 2, "BTTGridRow": 1,
        "BTTGridColumnSpan": 1, "BTTGridRowSpan": 1, "BTTGridGap": 10, "BTTCycleSteps": "2/3, 1-2/3, 2-3/3",
        "BTTUseVisibleFrame": 1, "BTTCareForStageManager": 0,
    ] }
}

private func runImport(_ a: Agent, _ json: String, dryRun: Bool = false, replace: Bool = false) -> [String: Any] {
    var input: [String: JSONValue] = ["json": .string(json)]
    if dryRun { input["dryRun"] = .bool(true) }
    if replace { input["replace"] = .bool(true) }
    let r = call(a, "import.btt", input)
    #expect(r["ok"] as? Bool == true, "\(r)")
    return (r["data"] as? [String: Any]) ?? [:]
}

private func imported(_ d: [String: Any]) -> [[String: Any]] { (d["imported"] as? [[String: Any]]) ?? [] }
private func skipped(_ d: [String: Any]) -> [[String: Any]] { (d["skipped"] as? [[String: Any]]) ?? [] }

@Suite struct BTTImportTests {
    @Test func exactFrameBecomesAPositionOnTheDisplayThatHoldsIt() throws {
        let (a, _) = agent(config: PanelerConfig())
        // Studio sits left of the laptop at (-2560, -458).
        let json = BTT.preset([BTT.key(19, name: "Editor", actions: [BTT.specific("{{-2560, -458}, {1700, 1440}}")])])
        let d = runImport(a, json)
        #expect(skipped(d).isEmpty)
        let position = try a.store.load().position("editor")
        #expect(position?.shortcut == "ctrl+opt+cmd+2")
        #expect(position?.frames.count == 1)
        let f = try #require(position?.frames.first)
        #expect(Rect(x: f.x, y: f.y, w: f.w, h: f.h) == Rect(x: 0, y: 0, w: 1700, h: 1440))
        #expect(try a.store.load().displays[f.display]?.match.uuid == "BBBB-STUDIO")
        #expect((d["namedDisplays"] as? [String])?.count == 1)
    }

    @Test func existingDisplayKeysAreReused() throws {
        let (a, _) = agent()
        let json = BTT.preset([BTT.key(20, name: "Wide", actions: [BTT.specific("{{100, 50}, {1000, 800}}")])])
        let d = runImport(a, json)
        #expect((d["namedDisplays"] as? [String]) == [])
        #expect(try a.store.load().position("wide")?.frames.first?.display == "laptop")
    }

    @Test func fixedSnapsMeasureEveryDisplaysVisibleArea() throws {
        let (a, _) = agent(config: PanelerConfig())
        let json = BTT.preset([BTT.key(123, name: "Left", actions: [["BTTPredefinedActionType": 19]])])
        _ = runImport(a, json)
        let position = try #require(try a.store.load().position("left"))
        #expect(position.fallback == .scale)
        #expect(position.frames.count == 2)
        for f in position.frames {
            #expect(f.area == .visible)
            #expect(f.x == 0 && f.y == 0)
        }
        let byDisplay = Dictionary(uniqueKeysWithValues: position.frames.map { ($0.w, $0.h) }.map { ($0.0, $0.1) })
        #expect(byDisplay[756] == 944) // laptop: half of 1512, visible height 944
        #expect(byDisplay[1280] == 1407) // studio
    }

    @Test func customMoveResizeLeftHalfWithFill() throws {
        let (a, _) = agent(config: PanelerConfig())
        _ = runImport(a, BTT.preset([BTT.key(18, actions: [BTT.custom(BTT.leftHalf, name: "Left half")])]))
        let position = try #require(try a.store.load().position("left-half"))
        #expect(position.shortcut == "ctrl+opt+cmd+1")
        let laptop = try #require(position.frames.first { $0.w == 756 })
        #expect(laptop.h == 944 && laptop.area == .visible)
    }

    @Test func gridCycleKeepsEveryStepInOrder() throws {
        let (a, _) = agent(config: PanelerConfig())
        _ = runImport(a, BTT.preset([BTT.key(17, name: "Thirds", actions: [BTT.custom(BTT.thirds)])]))
        let position = try #require(try a.store.load().position("thirds"))
        let laptopKey = try #require(try a.store.load().displays.first { $0.value.match.builtin == true }?.key)
        let frames = position.frames.filter { $0.display == laptopKey }
        // 1512 wide, two 10 pt gaps: a cell is 497.33.
        #expect(frames.map { $0.x } == [507, 0, 507])
        #expect(frames.map { $0.w } == [497, 1005, 1005])
        #expect(frames.allSatisfy { $0.h == 944 })
    }

    @Test func anchoredPointsWithYOffsetUp() {
        // Bottom-right corner, 20 pt in from the right and 30 pt up (BTT stores up as positive).
        var c = BTT.leftHalf
        c["BTTOriginToUse"] = 4; c["BTTScreenOrigin"] = 4
        c["BTTNewXAbsolute"] = -20; c["BTTNewYAbsolute"] = 30
        c["BTTChangeWidthRelative"] = 0; c["BTTNewWindowWidthAbsolute"] = 400
        c["BTTChangeHeightRelative"] = 0; c["BTTNewWindowHeightAbsolute"] = 300
        c["BTTUseVisibleFrame"] = 0
        guard case .success((.relative(let r), _)) = BTTImport.MoveResize(c).parse() else { Issue.record("not parsed"); return }
        #expect(r.frames(in: Rect(x: 0, y: 0, w: 1000, h: 800)) == [Rect(x: 580, y: 470, w: 400, h: 300)])
    }

    @Test func whatCantBeCopiedIsSkippedWithAReason() throws {
        let (a, _) = agent(config: PanelerConfig())
        var off = BTT.key(1, name: "Off", actions: [BTT.specific("{{0, 0}, {800, 600}}")])
        off["BTTEnabled2"] = 0
        let next = BTT.key(2, name: "Max on next display", actions: [["BTTPredefinedActionType": 48]])
        var moveOnly = BTT.leftHalf
        moveOnly["BTTChangeWindowWidth"] = 0
        let keepsWidth = BTT.key(3, name: "Keeps width", actions: [BTT.custom(moveOnly)])
        let elsewhere = BTT.key(4, name: "Far away", actions: [BTT.specific("{{9000, 9000}, {800, 600}}")])
        let notWindow = BTT.key(5, name: "Volume", actions: [["BTTPredefinedActionType": 7]])
        let d = runImport(a, BTT.preset([off, next, keepsWidth, elsewhere, notWindow]))
        #expect(imported(d).isEmpty)
        let names = skipped(d).map { $0["name"] as? String }
        #expect(names == ["Off", "Max on next display", "Keeps width", "Far away"])
        #expect(skipped(d).allSatisfy { !(($0["reason"] as? String) ?? "").isEmpty })
    }

    @Test func nextMonitorBecomesTheNextDisplayShortcut() throws {
        let (a, _) = agent(config: PanelerConfig())
        let next = BTT.key(124, name: "Next monitor", actions: [["BTTPredefinedActionType": 47]])
        // A second trigger for the same action keeps the first one's key.
        let again = BTT.key(123, name: "Also next", actions: [["BTTPredefinedActionType": 47]])
        let d = runImport(a, BTT.preset([next, again]))
        #expect(imported(d).isEmpty)
        let shortcuts = (d["shortcuts"] as? [[String: Any]]) ?? []
        #expect(shortcuts.map { $0["action"] as? String } == ["next-display"])
        #expect(shortcuts.first?["shortcut"] as? String == "ctrl+opt+cmd+right")
        #expect(skipped(d).map { $0["name"] as? String } == ["Also next"])
        #expect(try a.store.load().shortcuts == ["next-display": "ctrl+opt+cmd+right"])

        // Importing again changes nothing and says nothing about the same key.
        let twice = runImport(a, BTT.preset([next]))
        #expect(((twice["shortcuts"] as? [Any]) ?? []).isEmpty)
        #expect(skipped(twice).isEmpty)
    }

    @Test func nextMonitorNeverTakesAPositionsKey() throws {
        // ⌃⌥⌘1 is the Code position's.
        let (a, _) = agent()
        let d = runImport(a, BTT.preset([BTT.key(18, name: "Next monitor", actions: [["BTTPredefinedActionType": 47]])]))
        #expect(skipped(d).first?["reason"] as? String == "ctrl+opt+cmd+1 already opens \"Code\" in Paneler.")
        #expect(try a.store.load().shortcuts.isEmpty)
    }

    @Test func appSpecificTriggersAreSkipped() {
        let (a, _) = agent(config: PanelerConfig())
        let d = runImport(a, BTT.preset([BTT.key(1, name: "Xcode only", actions: [BTT.specific("{{0, 0}, {800, 600}}")])],
                                        app: "com.apple.dt.Xcode"))
        #expect(imported(d).isEmpty)
        #expect((skipped(d).first?["reason"] as? String)?.contains("com.apple.dt.Xcode") == true)
    }

    @Test func gesturesImportWithoutAShortcutAndSaySo() throws {
        let (a, _) = agent(config: PanelerConfig())
        let gesture: [String: Any] = [
            "BTTTriggerType": 113, "BTTTriggerClass": "BTTTriggerTypeTouchpadAll",
            "BTTTriggerTypeDescription": "Swipe left", "BTTActionsToExecute": [["BTTPredefinedActionType": 21]],
        ]
        let d = runImport(a, BTT.preset([gesture]))
        let first = try #require(imported(d).first)
        #expect((first["position"] as? [String: Any])?["shortcut"] == nil)
        #expect((first["notes"] as? [String])?.contains { $0.contains("trackpad gesture") } == true)
    }

    @Test func shortcutsPanelerAlreadyUsesAreNotTakenTwice() throws {
        let (a, _) = agent() // "code" is ctrl+opt+cmd+1
        let d = runImport(a, BTT.preset([
            BTT.key(18, name: "Mail", actions: [BTT.specific("{{0, 0}, {800, 600}}")]),
            BTT.key(20, name: "Notes", actions: [BTT.specific("{{0, 0}, {600, 600}}")]),
            BTT.key(20, name: "Notes again", actions: [BTT.specific("{{0, 0}, {500, 600}}")]),
        ]))
        let config = try a.store.load()
        #expect(config.position("mail")?.shortcut == nil)
        #expect(config.position("notes")?.shortcut == "ctrl+opt+cmd+3")
        #expect(config.position("notes-again")?.shortcut == nil)
        #expect(config.position("code")?.shortcut == "ctrl+opt+cmd+1")
        #expect(imported(d).count == 3)
    }

    @Test func fnShortcutsAreDropped() throws {
        let (a, _) = agent(config: PanelerConfig())
        let d = runImport(a, BTT.preset([BTT.key(18, 8_388_608 + 1_048_576, name: "Fn", actions: [BTT.specific("{{0, 0}, {800, 600}}")])]))
        #expect(try a.store.load().position("fn")?.shortcut == nil)
        #expect((imported(d).first?["notes"] as? [String])?.first?.contains("fn") == true)
    }

    @Test func existingPositionsStayUnlessReplace() throws {
        let (a, _) = agent()
        let json = BTT.preset([BTT.key(30, name: "Code", actions: [BTT.specific("{{0, 0}, {800, 600}}")])])
        let d = runImport(a, json)
        #expect(imported(d).isEmpty)
        #expect(try a.store.load().position("code")?.frames.count == 2)
        _ = runImport(a, json, replace: true)
        #expect(try a.store.load().position("code")?.frames.count == 1)
    }

    @Test func dryRunWritesNothing() throws {
        let (a, _) = agent(config: PanelerConfig())
        let d = runImport(a, BTT.preset([BTT.key(18, name: "X", actions: [BTT.specific("{{0, 0}, {800, 600}}")])]), dryRun: true)
        #expect(imported(d).count == 1)
        #expect(d["dryRun"] as? Bool == true)
        #expect(try a.store.load().positions.isEmpty)
        #expect(try a.store.load().displays.isEmpty)
    }

    @Test func getTriggersArraysAndOldStyleActionsRead() throws {
        // get_triggers returns a bare array; older BTT keeps the first action on the trigger itself.
        var t = BTT.key(18, name: "Old", actions: [])
        t["BTTPredefinedActionType"] = 446
        t["BTTGenericActionConfig"] = "{{10, 20}, {800, 600}}"
        let json = String(data: try JSONSerialization.data(withJSONObject: [t]), encoding: .utf8)!
        let (a, _) = agent(config: PanelerConfig())
        _ = runImport(a, json)
        let f = try #require(try a.store.load().position("old")?.frames.first)
        #expect((f.x, f.y, f.w, f.h) == (10, 20, 800, 600))
    }

    @Test func notJSONIsAClearError() {
        let (a, _) = agent()
        let r = call(a, "import.btt", ["json": .string("not json")])
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
    }

    @Test func gridCellsParse() {
        #expect(BTTImport.MoveResize.cell("1-2/3") == .init(col: 1, lastCol: 2, cols: 3, row: 1, lastRow: 1, rows: 1))
        #expect(BTTImport.MoveResize.cell("2/2:1-2/2") == .init(col: 2, lastCol: 2, cols: 2, row: 1, lastRow: 2, rows: 2))
        #expect(BTTImport.MoveResize.cell("4/3") == nil)
        #expect(BTTImport.MoveResize.cell("x") == nil)
    }
}
