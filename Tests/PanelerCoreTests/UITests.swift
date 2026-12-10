import Foundation
import Testing
@testable import PanelerCore

/// A Mail-like window: a toolbar, a To field, a body and a Send button, with
/// a second "Send Later" and a disabled "Send" in another pane.
final class FakeUI: WindowSystem, UISystem, @unchecked Sendable {
    let windows = FakeSystem()
    var controls: [UIControl]
    var reads = 0
    var ended = 0
    /// Ids that went away since the last read (the window changed).
    var stale: Set<String> = []
    private(set) var presses: [(String, PressKind)] = []
    private(set) var typed: [(String, Int32)] = []

    init(_ controls: [UIControl] = FakeUI.mail) { self.controls = controls }

    static func c(_ id: String, _ kind: String, _ label: String, x: Double, y: Double, enabled: Bool = true, value: String? = nil) -> UIControl {
        UIControl(id: id, kind: kind, role: kind == "text-field" ? "AXTextField" : "AXButton", label: label, value: value,
                  frame: Rect(x: x, y: y, w: 60, h: 22), enabled: enabled, app: "Mail", pid: 200, window: 77)
    }

    static let mail = [
        c("77/0.2", "button", "Send", x: 400, y: 10),
        c("77/0.1", "button", "Reply", x: 100, y: 10),
        c("77/0.3", "button", "Send Later", x: 500, y: 12),
        c("77/1.0", "text-field", "To:", x: 100, y: 60, value: "nick@example.com"),
        c("77/1.1", "text-area", "Message body", x: 100, y: 120),
        c("77/2.0", "button", "Send", x: 100, y: 500, enabled: false),
    ]

    func displays() throws -> [DisplayInfo] { try windows.displays() }
    func windows(app: String?) throws -> [WindowInfo] { try windows.windows(app: app) }
    func focusedWindow() throws -> WindowInfo { try windows.focusedWindow() }
    func window(id: UInt32) throws -> WindowInfo { try windows.window(id: id) }
    func setFrame(_ frame: Rect, of window: WindowInfo, animation: SnapAnimation?) throws -> Rect {
        try windows.setFrame(frame, of: window, animation: animation)
    }
    func hasAccessibility() -> Bool { true }

    func controls(_ scope: UIScope) throws -> UISnapshot {
        reads += 1
        stale = []
        return UISnapshot(app: controls.first?.app ?? "Mail", bundleID: controls.first?.bundleID, pid: 200, windows: [77], controls: controls)
    }

    func press(_ control: UIControl, _ kind: PressKind) throws {
        if stale.contains(control.id) { throw PanelerError(.staleControl, "gone") }
        presses.append((control.id, kind))
    }

    func type(_ text: String, pid: Int32) throws { typed.append((text, pid)) }
    func endAccess() { ended += 1 }
}

func uiAgent(_ ui: FakeUI = FakeUI()) -> Agent {
    Agent(system: ui, locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]))
}

@Suite struct UIQueryTests {
    let all = FakeUI.mail

    @Test func readingOrderIsRowsThenLeftToRight() {
        // Send (y 10) and Send Later (y 12) share a row with Reply.
        #expect(UIQuery.readingOrder(all).map(\.id) == ["77/0.1", "77/0.2", "77/0.3", "77/1.0", "77/1.1", "77/2.0"])
    }

    @Test func anExactLabelBeatsAPrefixAndDisabledLoses() throws {
        // "Send" matches Send exactly (and a disabled Send), and Send Later by prefix.
        #expect(try UIQuery.resolve("send", in: all).id == "77/0.2")
        #expect(try UIQuery.resolve("  SEND  ", in: all).id == "77/0.2")
    }

    @Test func idsAndPrefixesAndValues() throws {
        #expect(try UIQuery.resolve("77/1.1", in: all).label == "Message body")
        #expect(try UIQuery.resolve("send l", in: all).id == "77/0.3")
        #expect(try UIQuery.resolve("message", in: all).id == "77/1.1")
        // A field found by what's in it.
        #expect(try UIQuery.resolve("nick@", in: all).id == "77/1.0")
        // "Save…" is "save".
        let save = [FakeUI.c("1/0", "button", "Save…", x: 0, y: 0)]
        #expect(try UIQuery.resolve("Save", in: save).id == "1/0")
    }

    @Test func severalMatchesAskForAnIndexOrId() throws {
        let two = [FakeUI.c("1/0", "button", "OK", x: 0, y: 0), FakeUI.c("1/1", "button", "OK", x: 0, y: 100)]
        let e = #expect(throws: PanelerError.self) { try UIQuery.resolve("ok", in: two) }
        #expect(e?.code == .ambiguousControl)
        #expect(e?.message.contains("1/0") == true)
        #expect(try UIQuery.resolve("ok", in: two, index: 2).id == "1/1")
        #expect(throws: PanelerError.self) { try UIQuery.resolve("ok", in: two, index: 3) }
    }

    @Test func kindNarrows() throws {
        #expect(try UIQuery.resolve("to", in: all, kind: "text-field").id == "77/1.0")
        let e = #expect(throws: PanelerError.self) { try UIQuery.resolve("Reply", in: all, kind: "link") }
        #expect(e?.code == .noControl)
    }

    @Test func kindsComeFromRoles() {
        #expect(UIControl.kind(role: "AXTextField", subrole: "AXSearchField") == "search-field")
        #expect(UIControl.kind(role: "AXRadioButton", subrole: "AXTabButton") == "tab")
        #expect(UIControl.kind(role: "AXRadioButton", subrole: nil) == "radio")
        #expect(UIControl.kind(role: "AXGroup", subrole: nil) == nil)
        // Every kind a role gives is one --kind takes.
        for role in ["AXButton", "AXLink", "AXTextField", "AXTextArea", "AXComboBox", "AXTab", "AXCheckBox", "AXPopUpButton",
                     "AXMenuButton", "AXSlider", "AXIncrementor", "AXDisclosureTriangle", "AXMenuItem", "AXRow", "AXCell",
                     "AXColorWell", "AXDockItem", "AXImage", "AXStaticText", "AXOutlineRow", "AXMenuBarItem"] {
            #expect(UIControl.kind(role: role, subrole: nil).map(UIControl.kinds.contains) == true, "\(role)")
        }
    }
}

@Suite struct HintTests {
    @Test func upTo26ControlsGetOneLetterEach() {
        let labels = HintLabels.make(26)
        #expect(labels.count == 26)
        #expect(labels.allSatisfy { $0.count == 1 })
        #expect(Set(labels).count == 26)
        #expect(labels.prefix(4) == ["A", "S", "D", "F"])
    }

    @Test func labelsArePrefixFreeAndShort() {
        for n in [0, 1, 5, 27, 40, 200, 700] {
            let labels = HintLabels.make(n)
            #expect(labels.count == n)
            #expect(Set(labels).count == n)
            for a in labels { for b in labels where a != b { #expect(!b.hasPrefix(a), "\(a) starts \(b) for \(n)") } }
        }
        // 27 controls: 25 single letters, two pairs.
        let l = HintLabels.make(27)
        #expect(l.filter { $0.count == 1 }.count == 25)
        #expect(l.first == "A")
        #expect(HintLabels.make(700).map(\.count).max() == 3)
    }

    @Test func typingNarrowsThenPicks() {
        var controls: [UIControl] = []
        for i in 0..<30 { controls.append(FakeUI.c("1/\(i)", "button", "B\(i)", x: Double(i * 70), y: 0)) }
        var s = HintSession(controls)
        // Reading order: 1/0 gets A.
        #expect(s.labels["A"]?.id == "1/0")
        #expect(s.type("a") == .picked(controls[0]))

        var t = HintSession(controls)
        let pair = t.labels.keys.first { $0.count == 2 }!
        #expect(t.type(pair.first!) == .narrowed(String(pair.first!)))
        #expect(t.showing.allSatisfy { $0.hasPrefix(String(pair.first!)) })
        #expect(t.type("1") == .noMatch)
        #expect(t.type(pair.last!) == .picked(t.labels[pair]!))
    }

    @Test func backspaceUndoesThenCancels() {
        var controls: [UIControl] = []
        for i in 0..<30 { controls.append(FakeUI.c("1/\(i)", "button", "B\(i)", x: Double(i * 70), y: 0)) }
        var s = HintSession(controls)
        let pair = s.labels.keys.first { $0.count == 2 }!
        _ = s.type(pair.first!)
        #expect(s.backspace() == .narrowed(""))
        #expect(s.showing.count == 30)
        #expect(s.backspace() == .cancel)
    }
}

@Suite struct UICommandTests {
    @Test func listFiltersByKindAndQueryInReadingOrder() throws {
        let ui = FakeUI()
        let a = uiAgent(ui)
        let all = call(a, "ui.list", ["app": .string("Mail")])
        let data = all["data"] as! [String: Any]
        #expect((data["controls"] as! [[String: Any]]).map { $0["id"] as! String }.first == "77/0.1")
        let buttons = call(a, "ui.list", ["kind": .string("button"), "query": .string("send")])["data"] as! [String: Any]
        #expect((buttons["controls"] as! [[String: Any]]).count == 3)
        #expect(ui.ended == 2)
        let bad = call(a, "ui.list", ["kind": .string("knob")])
        #expect((bad["error"] as! [String: Any])["code"] as? String == "BAD_INPUT")
    }

    @Test func pressByLabelReadsAndPresses() {
        let ui = FakeUI()
        let a = uiAgent(ui)
        let r = call(a, "ui.press", ["control": .string("Send"), "app": .string("Mail")])
        #expect(r["ok"] as? Bool == true)
        #expect(ui.presses.map(\.0) == ["77/0.2"])
        #expect(ui.presses.first?.1 == .press)
        #expect(ui.ended == 1)
    }

    @Test func pressByIdUsesTheLastListWithoutReadingAgain() {
        let ui = FakeUI()
        let a = uiAgent(ui)
        _ = call(a, "ui.list", ["app": .string("Mail")])
        #expect(ui.reads == 1)
        _ = call(a, "ui.press", ["control": .string("77/0.3")])
        #expect(ui.reads == 1)
        #expect(ui.presses.map(\.0) == ["77/0.3"])
    }

    @Test func aStaleIdIsReadAgainAndPressedIfStillThere() {
        let ui = FakeUI()
        let a = uiAgent(ui)
        _ = call(a, "ui.list", ["app": .string("Mail")])
        ui.stale = ["77/0.3"]
        let ok = call(a, "ui.press", ["control": .string("77/0.3")])
        #expect(ok["ok"] as? Bool == true)
        #expect(ui.reads == 2)

        // Gone for good: the window lost that control.
        _ = call(a, "ui.list", ["app": .string("Mail")])
        ui.controls.removeAll { $0.id == "77/0.3" }
        ui.stale = ["77/0.3"]
        let gone = call(a, "ui.press", ["control": .string("77/0.3")])
        #expect((gone["error"] as! [String: Any])["code"] as? String == "STALE_CONTROL")
    }

    @Test func textFieldsAreFocusedAndClickIsOnRequest() {
        let ui = FakeUI()
        let a = uiAgent(ui)
        _ = call(a, "ui.press", ["control": .string("To:")])
        _ = call(a, "ui.press", ["control": .string("Reply"), "click": .bool(true)])
        #expect(ui.presses.map(\.1) == [.focus, .click])
    }

    @Test func aDisabledControlIsRefused() {
        let ui = FakeUI([FakeUI.c("1/0", "button", "Send", x: 0, y: 0, enabled: false)])
        let r = call(uiAgent(ui), "ui.press", ["control": .string("Send")])
        #expect(r["ok"] as? Bool == false)
        #expect(ui.presses.isEmpty)
    }

    @Test func typeIntoAFieldThenEnter() {
        let ui = FakeUI()
        let a = uiAgent(ui)
        let r = call(a, "ui.type", ["text": .string("hello"), "into": .string("Message body"), "enter": .bool(true)])
        #expect(r["ok"] as? Bool == true)
        #expect(ui.presses.map(\.0) == ["77/1.1"])
        #expect(ui.typed.first?.0 == "hello\n")
        #expect(ui.typed.first?.1 == 200)
        // Without --into: the app's focused control.
        _ = call(a, "ui.type", ["text": .string("x"), "app": .string("Mail")])
        #expect(ui.typed.count == 2)
        #expect((call(a, "ui.type", ["text": .string("")])["ok"] as? Bool) == false)
    }

    @Test func withoutTheAppTheCommandsSayWhy() {
        let (a, _) = agent()
        let r = call(a, "ui.list")
        #expect((r["error"] as! [String: Any])["code"] as? String == "NOT_AVAILABLE")
        let h = call(a, "ui.hints")
        #expect((h["error"] as! [String: Any])["code"] as? String == "NOT_AVAILABLE")
    }
}

@Suite struct ProtectedAppTests {
    static func settings() -> FakeUI {
        var c = FakeUI.c("9/0", "checkbox", "Paneler", x: 0, y: 0)
        c.bundleID = "com.apple.systempreferences"
        c.app = "System Settings"
        return FakeUI([c])
    }

    @Test func neverPressesOrTypesInSystemSettings() {
        let ui = ProtectedAppTests.settings()
        let a = uiAgent(ui)
        let r = call(a, "ui.press", ["control": .string("Paneler")])
        #expect((r["error"] as! [String: Any])["code"] as? String == "PROTECTED_APP")
        let t = call(a, "ui.type", ["text": .string("x"), "into": .string("Paneler")])
        #expect((t["error"] as! [String: Any])["code"] as? String == "PROTECTED_APP")
        // A name it doesn't have is refused as protected too, not NO_CONTROL.
        let missing = call(a, "ui.press", ["control": .string("No Such Button")])
        #expect((missing["error"] as! [String: Any])["code"] as? String == "PROTECTED_APP")
        #expect(ui.presses.isEmpty)
        #expect(ui.typed.isEmpty)
        // Listing only reads.
        #expect(call(a, "ui.list")["ok"] as? Bool == true)
        #expect(throws: PanelerError.self) { try a.hintControls(UIScope()) }
    }
}
