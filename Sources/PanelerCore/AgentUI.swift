import Foundation

/// What `ui hints` asks the app to show.
public struct HintsRequest: Equatable, Sendable {
    public var scope: UIScope
    public init(scope: UIScope) { self.scope = scope }
}

extension Agent {
    static let uiCommands = ["ui.list", "ui.press", "ui.type", "ui.hints"]

    /// The controls Accessibility gives: the GUI's hints and the CLI's `ui` commands.
    var ui: UISystem { (system as? UISystem) ?? NoUI() }

    func uiCommand(_ command: String, _ input: Input) throws -> any Encodable {
        switch command {
        case "ui.list": return try uiList(input)
        case "ui.press": return try uiPress(input)
        case "ui.type": return try uiType(input)
        case "ui.hints":
            try host.showHints(HintsRequest(scope: try uiScope(input)))
            return ["shown": true]
        default: throw PanelerError(.unknownCommand, "There's no command \"\(command)\".")
        }
    }

    func uiScope(_ input: Input) throws -> UIScope {
        let window = try input.int("window")
        if let window, window <= 0 || window > Int(UInt32.max) { throw PanelerError(.badInput, "window must be a window id from `paneler windows list`.") }
        return UIScope(app: try input.string("app"), window: window.map(UInt32.init), allWindows: try input.bool("allWindows") ?? false)
    }

    func uiKind(_ input: Input) throws -> String? {
        guard let kind = try input.string("kind") else { return nil }
        guard UIControl.kinds.contains(kind) else {
            throw PanelerError(.badInput, "\"\(kind)\" isn't a kind of control.", hint: "Use one of: \(UIControl.kinds.joined(separator: ", ")).")
        }
        return kind
    }

    /// Reads the controls in scope and remembers them, so `ui press <id>`
    /// right after uses the same read.
    func readControls(_ scope: UIScope) throws -> UISnapshot {
        let snapshot = try ui.controls(scope)
        rememberUI(snapshot, scope)
        return snapshot
    }

    // MARK: - Keyboard hints

    /// What keyboard hints label: the enabled controls in scope. Chrome and
    /// Electron's web accessibility stays on until the hint is pressed (`ui
    /// press` turns it off) or `endHints()`.
    public func hintControls(_ scope: UIScope) throws -> UISnapshot {
        var snapshot = try readControls(scope)
        do { try ProtectedApps.refuse(snapshot.bundleID, app: snapshot.app) } catch { ui.endAccess(); throw error }
        snapshot.controls = snapshot.controls.filter(\.enabled)
        return snapshot
    }

    /// The hints closed without a pick.
    public func endHints() { ui.endAccess() }

    // MARK: - ui list

    func uiList(_ input: Input) throws -> UISnapshot {
        defer { ui.endAccess() }
        let kind = try uiKind(input)
        let query = try input.string("query").map(UIQuery.normalize)
        var snapshot = try readControls(try uiScope(input))
        snapshot.controls = UIQuery.readingOrder(snapshot.controls.filter { c in
            (kind == nil || c.kind == kind)
                && (query.map { q in UIQuery.normalize(c.label).contains(q) || (c.value.map { UIQuery.normalize($0).contains(q) } ?? false) } ?? true)
        })
        return snapshot
    }

    // MARK: - ui press

    public struct Pressed: Encodable {
        public var control: UIControl
        public var how: PressKind
    }

    /// The control `input` names: its id from the last read when it's still
    /// there, else a fresh read of the scope.
    func namedControl(_ input: Input, key: String) throws -> (UIControl, UIScope) {
        let name = try input.requireString(key)
        let scope = try uiScope(input)
        let kind = try uiKind(input)
        let index = try input.int("index")
        if let (last, lastScope) = lastUI(), let c = last.controls.first(where: { $0.id == name }) {
            return (c, UIScope(window: c.window == 0 ? nil : c.window, pid: c.pid).merging(lastScope))
        }
        let snapshot = try readControls(scope)
        // Refused before the name is looked up, so a protected app answers
        // PROTECTED_APP whatever was asked for, not whether it has that control.
        try ProtectedApps.refuse(snapshot.bundleID, app: snapshot.app)
        return (try UIQuery.resolve(name, in: snapshot.controls, kind: kind, index: index), scope)
    }

    func uiPress(_ input: Input) throws -> Pressed {
        defer { ui.endAccess() }
        var (control, scope) = try namedControl(input, key: "control")
        try ProtectedApps.refuse(control.bundleID, app: control.app)
        let click = try input.bool("click") ?? false
        let how: PressKind = click ? .click : control.isTextInput ? .focus : .press
        guard control.enabled else {
            throw PanelerError(.badInput, "\"\(control.label)\" is turned off (disabled) in \(control.app) right now.")
        }
        do {
            try ui.press(control, how)
        } catch let e as PanelerError where e.code == .staleControl {
            // The window changed since that read: read again and press the
            // same control if it's still there.
            let fresh = try readControls(UIScope(app: scope.app, window: scope.window, allWindows: scope.allWindows, pid: control.pid))
            guard let again = fresh.controls.first(where: { $0.id == control.id && $0.role == control.role }) else { throw e }
            control = again
            try ui.press(control, how)
        }
        return Pressed(control: control, how: how)
    }

    // MARK: - ui type

    public struct Typed: Encodable {
        public var characters: Int
        public var app: String
        public var into: UIControl?
    }

    func uiType(_ input: Input) throws -> Typed {
        defer { ui.endAccess() }
        var text = try input.requireString("text")
        if try input.bool("enter") ?? false { text += "\n" }
        guard !text.isEmpty else { throw PanelerError(.badInput, "text is empty.") }
        if input.has("into") {
            let (control, _) = try namedControl(input, key: "into")
            try ProtectedApps.refuse(control.bundleID, app: control.app)
            guard control.enabled else { throw PanelerError(.badInput, "\"\(control.label)\" is turned off (disabled) right now.") }
            // A text field gets the cursor; anything else (a web editor, a
            // canvas) gets a real click, which also brings the app to the front.
            try ui.press(control, control.isTextInput ? .focus : .click)
            try ui.type(text, pid: control.pid)
            return Typed(characters: text.count, app: control.app, into: control)
        }
        let snapshot = try readControls(try uiScope(input))
        try ProtectedApps.refuse(snapshot.bundleID, app: snapshot.app)
        try ui.type(text, pid: snapshot.pid)
        return Typed(characters: text.count, app: snapshot.app, into: snapshot.controls.first(where: \.focused))
    }
}

extension UIScope {
    /// This scope, with what it leaves open taken from `other`.
    func merging(_ other: UIScope) -> UIScope {
        UIScope(app: app ?? other.app, window: window ?? other.window, allWindows: allWindows || other.allWindows, pid: pid ?? other.pid)
    }
}
