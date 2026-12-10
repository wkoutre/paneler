import Foundation

/// A control in another app's window that a person can click or type into: a
/// button, a link, a text field, a tab, a checkbox… as Accessibility reports
/// it. Keyboard hints label these, and `paneler ui list` returns them.
public struct UIControl: Codable, Equatable, Sendable {
    /// Where the control sits in its window's Accessibility tree, as
    /// "<window>/<path>" (e.g. "4521/0.3.1"). The same control keeps its id
    /// while the window's layout stays the same; `paneler ui press <id>` takes it.
    public var id: String
    /// What kind of control, in plain words (`UIControl.kinds`).
    public var kind: String
    /// macOS's own role, e.g. AXButton.
    public var role: String
    public var subrole: String?
    /// The words a person would use for it: its title, else its description,
    /// placeholder or help. Empty when the app gives none.
    public var label: String
    /// A text field's text, a checkbox's 0 or 1, a slider's number.
    public var value: String?
    /// Global top-left space, points.
    public var frame: Rect
    public var enabled: Bool
    public var focused: Bool
    public var app: String
    public var bundleID: String?
    public var pid: Int32
    /// CGWindowID of its window; 0 when macOS wouldn't say.
    public var window: UInt32
    /// Accessibility actions it takes, e.g. AXPress, AXShowMenu.
    public var actions: [String]

    public init(
        id: String, kind: String, role: String, subrole: String? = nil, label: String, value: String? = nil,
        frame: Rect, enabled: Bool = true, focused: Bool = false, app: String, bundleID: String? = nil, pid: Int32 = 0, window: UInt32 = 0,
        actions: [String] = ["AXPress"]
    ) {
        self.id = id
        self.kind = kind
        self.role = role
        self.subrole = subrole
        self.label = label
        self.value = value
        self.frame = frame
        self.enabled = enabled
        self.focused = focused
        self.app = app
        self.bundleID = bundleID
        self.pid = pid
        self.window = window
        self.actions = actions
    }

    /// Takes text, so pressing it means putting the cursor in it.
    public var isTextInput: Bool { UIControl.textKinds.contains(kind) }

    public static let textKinds: Set<String> = ["text-field", "search-field", "text-area", "combo-box"]

    /// The kinds `--kind` takes, by macOS role (and subrole).
    public static func kind(role: String, subrole: String?) -> String? {
        switch (role, subrole ?? "") {
        case ("AXTextField", "AXSearchField"): return "search-field"
        case ("AXTextField", _): return "text-field"
        case ("AXTextArea", _): return "text-area"
        case ("AXComboBox", _): return "combo-box"
        case ("AXRadioButton", "AXTabButton"), ("AXTab", _): return "tab"
        case ("AXButton", _): return "button"
        case ("AXLink", _): return "link"
        case ("AXCheckBox", _): return "checkbox"
        case ("AXRadioButton", _): return "radio"
        case ("AXPopUpButton", _): return "popup"
        case ("AXMenuButton", _): return "menu-button"
        case ("AXSlider", _), ("AXIncrementor", _): return "slider"
        case ("AXDisclosureTriangle", _): return "disclosure"
        case ("AXMenuItem", _), ("AXMenuBarItem", _): return "menu-item"
        case ("AXRow", _), ("AXOutlineRow", _): return "row"
        case ("AXCell", _): return "cell"
        case ("AXColorWell", _): return "color-well"
        case ("AXDockItem", _): return "dock-item"
        // These only count when they take AXPress (checked by the reader).
        case ("AXImage", _): return "image"
        case ("AXStaticText", _): return "text"
        default: return nil
        }
    }

    /// Every kind, for `--kind`.
    public static let kinds = [
        "button", "link", "text-field", "search-field", "text-area", "combo-box", "tab", "checkbox", "radio",
        "popup", "menu-button", "slider", "disclosure", "menu-item", "row", "cell", "color-well", "dock-item",
        "image", "text",
    ]

    /// Roles that are controls only when they take AXPress.
    public static let pressOnlyRoles: Set<String> = ["AXImage", "AXStaticText", "AXCell", "AXRow"]
}

/// Which windows to read controls from.
public struct UIScope: Equatable, Sendable {
    /// An app's name or bundle id; nil means the app in front.
    public var app: String?
    /// One window by id (`paneler windows list`); nil means the app's windows.
    public var window: UInt32?
    /// Every window of the app instead of only its focused one.
    public var allWindows: Bool
    /// The app by process id (set when pressing a control Paneler listed).
    public var pid: Int32?

    public init(app: String? = nil, window: UInt32? = nil, allWindows: Bool = false, pid: Int32? = nil) {
        self.app = app
        self.window = window
        self.allWindows = allWindows
        self.pid = pid
    }
}

/// One read of an app's controls.
public struct UISnapshot: Codable, Equatable, Sendable {
    public var app: String
    public var bundleID: String?
    public var pid: Int32
    /// The windows that were read.
    public var windows: [UInt32]
    /// In reading order: top to bottom, then left to right.
    public var controls: [UIControl]
    /// The app's tree was bigger than Paneler reads at once; some controls are missing.
    public var truncated: Bool
    /// Paneler turned on the app's web accessibility (Chrome, Electron) to read it.
    public var webAccess: Bool
    /// How long the read took.
    public var ms: Int

    public init(app: String, bundleID: String? = nil, pid: Int32, windows: [UInt32], controls: [UIControl],
                truncated: Bool = false, webAccess: Bool = false, ms: Int = 0) {
        self.app = app
        self.bundleID = bundleID
        self.pid = pid
        self.windows = windows
        self.controls = controls
        self.truncated = truncated
        self.webAccess = webAccess
        self.ms = ms
    }
}

/// How a control was pressed.
public enum PressKind: String, Codable, Sendable {
    /// Accessibility's AXPress: works with the app in the background, the pointer stays put.
    case press
    /// The cursor put in a text field (AXFocused).
    case focus
    /// A real mouse click at the control's center: the app comes to the front first.
    case click
}

/// What PanelerCore needs from macOS to read and use other apps' controls.
/// The app implements it with Accessibility (PanelerSystem); tests use a fake.
public protocol UISystem: Sendable {
    /// Reads the controls in scope. Controls with no size or out of view are left out.
    func controls(_ scope: UIScope) throws -> UISnapshot
    /// Presses a control from the last read. Throws `.staleControl` when the
    /// window changed since and the control is gone.
    func press(_ control: UIControl, _ kind: PressKind) throws
    /// Types text as keystrokes into the app's focused control; the app comes
    /// to the front first. `\n` presses Return and `\t` Tab.
    func type(_ text: String, pid: Int32) throws
    /// Puts back what reading changed in the apps it read (Chrome and
    /// Electron's web accessibility). Called when a command or the hints are done.
    func endAccess()
}

extension UISystem {
    public func endAccess() {}
}

/// No controls: the CLI's tests and Linux.
public struct NoUI: UISystem {
    public init() {}
    static let error = PanelerError(.notAvailable, "Reading other apps' controls needs the Paneler app on a Mac.",
                                    hint: "Open Paneler.app, then try again.")
    public func controls(_ scope: UIScope) throws -> UISnapshot { throw Self.error }
    public func press(_ control: UIControl, _ kind: PressKind) throws { throw Self.error }
    public func type(_ text: String, pid: Int32) throws { throw Self.error }
}

/// Apps Paneler never presses or types in: they guard the Mac's permissions,
/// passwords and sign-in. Paneler holds Accessibility, and any program running
/// as you can ask it to press a control, so it must never become the way a
/// program turns on a permission (or approves a prompt) without you.
public enum ProtectedApps {
    public static let bundleIDs: Set<String> = [
        "com.apple.systempreferences", // System Settings: Privacy & Security, Login Items…
        "com.apple.SecurityAgent", // password and admin prompts
        "com.apple.UserNotificationCenter", // "would like to access" permission alerts
        "com.apple.coreautha", "com.apple.LocalAuthentication.UIAgent", // Touch ID prompts
        "com.apple.keychainaccess", "com.apple.Passwords",
        "com.apple.loginwindow",
        "com.wkoutre.perch", // Paneler itself
    ]

    public static func refuse(_ bundleID: String?, app: String) throws {
        guard let bundleID, bundleIDs.contains(bundleID) else { return }
        throw PanelerError(.protectedApp, "Paneler doesn't press or type in \(app): it guards your Mac's permissions and passwords.",
                           hint: "Do this step yourself, with the mouse or keyboard.")
    }
}

/// Finding the one control a person or an agent named.
public enum UIQuery {
    /// Lower case, single spaces, no trailing ellipsis, so "Save…" matches "save".
    public static func normalize(_ text: String) -> String {
        var t = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for tail in ["…", "..."] where t.hasSuffix(tail) { t = String(t.dropLast(tail.count)).trimmingCharacters(in: .whitespaces) }
        return t
    }

    /// Top to bottom, then left to right. A control whose top is within 4
    /// points of the first one in a row joins that row.
    public static func readingOrder(_ controls: [UIControl]) -> [UIControl] {
        let byTop = controls.sorted { ($0.frame.y, $0.frame.x, $0.id) < ($1.frame.y, $1.frame.x, $1.id) }
        var rows: [[UIControl]] = []
        for c in byTop {
            if let first = rows.last?.first, c.frame.y - first.frame.y <= 4 { rows[rows.count - 1].append(c) } else { rows.append([c]) }
        }
        return rows.flatMap { $0.sorted { ($0.frame.x, $0.id) < ($1.frame.x, $1.id) } }
    }

    /// The control `text` names among `controls`: its id, else its exact
    /// label, else the one label starting with it, else the one containing it
    /// (or its value). `index` (from 1, in reading order) picks among several.
    public static func resolve(_ text: String, in controls: [UIControl], kind: String? = nil, index: Int? = nil) throws -> UIControl {
        if let byID = controls.first(where: { $0.id == text }) { return byID }
        let wanted = normalize(text)
        guard !wanted.isEmpty else { throw PanelerError(.badInput, "Name the control: its label or its id from `paneler ui list`.") }
        let pool = readingOrder(controls.filter { kind == nil || $0.kind == kind })
        let tiers: [(UIControl) -> Bool] = [
            { normalize($0.label) == wanted },
            { normalize($0.label).hasPrefix(wanted) },
            { normalize($0.label).contains(wanted) || ($0.value.map { normalize($0).contains(wanted) } ?? false) },
        ]
        for matches in tiers {
            var found = pool.filter(matches)
            // A disabled control only wins when nothing enabled matches.
            if found.contains(where: \.enabled) { found = found.filter(\.enabled) }
            guard !found.isEmpty else { continue }
            if let index {
                guard index >= 1, index <= found.count else {
                    throw PanelerError(.badInput, "There are \(found.count) controls named \"\(text)\"; --index goes from 1 to \(found.count).")
                }
                return found[index - 1]
            }
            if found.count == 1 { return found[0] }
            let list = found.prefix(8).map { "\($0.id) (\($0.kind) \"\($0.label)\")" }.joined(separator: ", ")
            throw PanelerError(.ambiguousControl, "\(found.count) controls match \"\(text)\": \(list).",
                               hint: "Pass the id, or --index 1 to \(found.count) in reading order, or --kind.")
        }
        let what = kind.map { "\($0) " } ?? ""
        throw PanelerError(.noControl, "No \(what)control matches \"\(text)\".",
                           hint: "Run `paneler ui list` with the same --app to see every control and its label.")
    }
}
