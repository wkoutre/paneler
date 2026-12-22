import AppKit
import ApplicationServices
import PanelerCore

/// What the last read of another app's controls left behind: the live
/// elements by control id (so a press finds what was listed), and the web
/// accessibility Paneler turned on and must turn off again.
final class UIState: @unchecked Sendable {
    private let lock = NSLock()
    private var elements: [String: AXUIElement] = [:]
    private var windows: [UInt32: AXUIElement] = [:]
    /// pid → the app element and the attributes Paneler set to true on it.
    private var holds: [pid_t: (AXUIElement, [String])] = [:]
    private var chromium: [String: Bool] = [:]

    func remember(elements: [String: AXUIElement], windows: [UInt32: AXUIElement]) {
        lock.lock(); defer { lock.unlock() }
        self.elements = elements
        self.windows = windows
    }

    func element(_ id: String) -> AXUIElement? {
        lock.lock(); defer { lock.unlock() }
        return elements[id]
    }

    func window(_ id: UInt32) -> AXUIElement? {
        lock.lock(); defer { lock.unlock() }
        return windows[id]
    }

    func holding(_ pid: pid_t) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return holds[pid] != nil
    }

    func hold(_ pid: pid_t, _ app: AXUIElement, _ attributes: [String]) {
        lock.lock(); defer { lock.unlock() }
        holds[pid] = (app, attributes)
    }

    func takeHolds() -> [(AXUIElement, [String])] {
        lock.lock(); defer { lock.unlock() }
        let all = Array(holds.values)
        holds = [:]
        return all
    }

    /// Whether the app at `bundle` is built on Chromium (Chrome, Brave, Arc,
    /// Dia, Edge) or Electron (Slack, VS Code, Notion…). Their windows show
    /// no web content to Accessibility until asked. Told apart by the renderer
    /// helper app they all ship; read once per app.
    func isChromium(_ bundle: URL?) -> Bool {
        guard let bundle else { return false }
        lock.lock()
        if let known = chromium[bundle.path] { lock.unlock(); return known }
        lock.unlock()
        let found = Self.hasRendererHelper(bundle)
        lock.lock(); chromium[bundle.path] = found; lock.unlock()
        return found
    }

    static func hasRendererHelper(_ bundle: URL) -> Bool {
        let fm = FileManager.default
        let frameworks = bundle.appendingPathComponent("Contents/Frameworks")
        guard let items = try? fm.contentsOfDirectory(atPath: frameworks.path) else { return false }
        // Electron: "<App> Helper (Renderer).app" sits in Contents/Frameworks.
        if items.contains(where: { $0.hasSuffix("Helper (Renderer).app") }) { return true }
        // Chromium browsers: inside their framework, in Helpers (or a version
        // folder's Helpers). Its name varies: "Google Chrome Framework",
        // "Brave Browser Framework", Dia and Arc's "ArcCore".
        for fw in items where fw.hasSuffix(".framework") {
            let root = frameworks.appendingPathComponent(fw)
            var helpers = [root.appendingPathComponent("Helpers"), root.appendingPathComponent("Versions/Current/Helpers")]
            if let versions = try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("Versions").path) {
                helpers += versions.map { root.appendingPathComponent("Versions/\($0)/Helpers") }
            }
            for h in helpers {
                if let apps = try? fm.contentsOfDirectory(atPath: h.path), apps.contains(where: { $0.hasSuffix("Helper (Renderer).app") }) {
                    return true
                }
            }
        }
        return false
    }
}

/// Reading and using other apps' controls through Accessibility, for keyboard
/// hints and `paneler ui`. Uses only the Accessibility permission Paneler
/// already has: reading the tree, AXPress, and posting the clicks and
/// keystrokes that `ui press --click` and `ui type` send.
extension MacWindowSystem: UISystem {
    /// The most elements one read visits, and the longest it takes. A window
    /// past either is listed in part (`truncated`).
    static let maxNodes = 8000
    static let readBudget: TimeInterval = 2.5

    public func controls(_ scope: UIScope) throws -> UISnapshot {
        try requireTrust()
        let started = Date()
        let (running, windowElements) = try target(scope)
        let pid = running.processIdentifier
        let appEl = element(app: pid)
        _ = beginWebAccess(running, appEl, window: windowElements.first)
        // The walk's own budget starts once the page's tree is there.
        let walkStarted = Date()

        var found: [UIControl] = []
        var byID: [String: AXUIElement] = [:]
        var byWindow: [UInt32: AXUIElement] = [:]
        var visited = 0
        var truncated = false
        let name = running.localizedName ?? running.bundleIdentifier ?? "?"
        var ids: [UInt32] = []
        for (i, w) in windowElements.enumerated() {
            let number = Self.number(of: w) ?? 0
            ids.append(number)
            byWindow[number] = w
            guard let frame = readFrame(w) else { continue }
            let prefix = number == 0 ? "w\(i)" : String(number)
            var walk = Walk(app: name, bundleID: running.bundleIdentifier, pid: pid, window: number, prefix: prefix, deadline: walkStarted.addingTimeInterval(Self.readBudget))
            walk.visit(w, path: [], clip: frame, depth: 0, system: self)
            found += walk.found
            byID.merge(walk.elements) { a, _ in a }
            visited += walk.visited
            truncated = truncated || walk.truncated
        }
        uiState.remember(elements: byID, windows: byWindow)
        return UISnapshot(app: name, bundleID: running.bundleIdentifier, pid: pid, windows: ids,
                          controls: UIQuery.readingOrder(found), truncated: truncated, webAccess: uiState.holding(pid),
                          ms: Int(Date().timeIntervalSince(started) * 1000))
    }

    /// The app and the windows a scope means.
    func target(_ scope: UIScope) throws -> (NSRunningApplication, [AXUIElement]) {
        var running: NSRunningApplication?
        var single: AXUIElement?
        if let id = scope.window {
            guard let (el, app) = find(id: id, pid: scope.pid) else {
                throw PanelerError(.noWindow, "There's no window \(id).", hint: "Run `paneler windows list` for ids.")
            }
            running = app
            single = el
        } else if let pid = scope.pid {
            running = NSRunningApplication(processIdentifier: pid)
        } else if let app = scope.app {
            running = Self.apps(matching: app).first
            if running == nil {
                throw PanelerError(.noWindow, "No running app matches \"\(app)\".", hint: "Use its name or bundle id, as `paneler windows list` shows.")
            }
        } else if let (el, app) = try focusedElement() {
            running = app
            single = el
        }
        guard let running else { throw PanelerError(.noWindow, "There's no app in front.", hint: "Pass --app.") }
        if let single, !scope.allWindows { return (running, [single]) }
        let appEl = element(app: running.processIdentifier)
        if scope.allWindows {
            let all = elements(of: appEl).filter { (copy($0, kAXMinimizedAttribute) as? Bool) != true }
            guard !all.isEmpty else { throw noWindows(running) }
            return (running, all)
        }
        if let w = copy(appEl, kAXFocusedWindowAttribute) { return (running, [w as! AXUIElement]) }
        if let w = copy(appEl, kAXMainWindowAttribute) { return (running, [w as! AXUIElement]) }
        guard let w = elements(of: appEl).first else { throw noWindows(running) }
        return (running, [w])
    }

    private func noWindows(_ app: NSRunningApplication) -> PanelerError {
        PanelerError(.noWindow, "\(app.localizedName ?? "That app") has no open window.")
    }

    // MARK: - Chrome and Electron

    /// Chromium and Electron apps show their web content to Accessibility only
    /// once asked: AXManualAccessibility (no side effects), else
    /// AXEnhancedUserInterface (which also makes their window resizes
    /// animate, so it's never left on). Paneler sets the first one that
    /// makes the page's content appear, only while it reads or hints show,
    /// and `endAccess` turns it off again. Nothing is set when the page
    /// already shows (someone else, VoiceOver or another tool, turned it on).
    /// Chromium never lets AXManualAccessibility be read back (measured on
    /// Chrome and Dia, macOS 27.2: kAXErrorAttributeUnsupported), so what
    /// tells whether it took is the page's content appearing.
    /// Returns whether Paneler turned anything on now.
    func beginWebAccess(_ app: NSRunningApplication, _ appEl: AXUIElement, window: AXUIElement?) -> Bool {
        let pid = app.processIdentifier
        guard !uiState.holding(pid), uiState.isChromium(app.bundleURL) else { return false }
        if let window, webAreaHasContent(window) == true { return false }
        if (copy(appEl, "AXEnhancedUserInterface") as? Bool) == true { return false }
        var set: [String] = []
        for attribute in ["AXManualAccessibility", "AXEnhancedUserInterface"] {
            // Brave refuses AXManualAccessibility outright
            // (kAXErrorAttributeUnsupported, measured on macOS 27.2): it never
            // takes, so there's nothing to wait for or turn off.
            if AXUIElementSetAttributeValue(appEl, attribute as CFString, kCFBooleanTrue) == .attributeUnsupported { continue }
            set.append(attribute)
            uiState.hold(pid, appEl, set)
            guard let window else { return true }
            // The page's content showed: done. Still nothing (an empty web
            // area, or none yet): this app ignores that attribute, try the next.
            if waitForWebContent(in: window) == true { return true }
        }
        return true
    }

    /// Chromium builds the tree of the page after it's asked to, a moment
    /// later: about 2 s in a freshly launched Brave in front (measured on
    /// macOS 27.2). Waits (at most 3 s) for the window's web area to have
    /// content, and says whether it came.
    func waitForWebContent(in window: AXUIElement) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        repeat {
            if webAreaHasContent(window) == true { return true }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date() < deadline
        return false
    }

    /// nil when the window has no web area within a few levels.
    func webAreaHasContent(_ window: AXUIElement) -> Bool? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var seen = 0
        var sawWebArea = false
        while !queue.isEmpty, seen < 400 {
            let (el, depth) = queue.removeFirst()
            seen += 1
            let kids = (copy(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
            if (copy(el, kAXRoleAttribute) as? String) == "AXWebArea" {
                sawWebArea = true
                if !kids.isEmpty { return true }
                continue
            }
            if depth < 10 { queue += kids.map { ($0, depth + 1) } }
        }
        return sawWebArea ? false : nil
    }

    public func endAccess() {
        for (app, attributes) in uiState.takeHolds() {
            for a in attributes { AXUIElementSetAttributeValue(app, a as CFString, kCFBooleanFalse) }
        }
    }

    // MARK: - Pressing and typing

    public func press(_ control: UIControl, _ kind: PressKind) throws {
        try requireTrust()
        guard let el = uiState.element(control.id), (copy(el, kAXRoleAttribute) as? String) == control.role else {
            throw PanelerError(.staleControl, "\(control.app)'s window changed, and \"\(control.label)\" isn't where it was.",
                               hint: "Run `paneler ui list` again for the current ids.")
        }
        switch kind {
        case .press:
            let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
            switch r {
            // An app that opens a modal sheet or dialog on press often answers
            // only after it closes, so a timeout here means it was pressed.
            case .success, .cannotComplete: return
            case .invalidUIElement:
                throw PanelerError(.staleControl, "\"\(control.label)\" is gone from \(control.app)'s window.",
                                   hint: "Run `paneler ui list` again for the current ids.")
            default:
                // No AXPress (rows, cells, some web controls): a real click does it.
                try click(control, el)
            }
        case .focus:
            if AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue) != .success
                || (copy(el, kAXFocusedAttribute) as? Bool) != true {
                try click(control, el)
            }
        case .click:
            try click(control, el)
        }
    }

    /// A real left click at the control's center, with its app in front and
    /// its window raised, so the click lands on it. The pointer goes back
    /// where it was.
    func click(_ control: UIControl, _ el: AXUIElement) throws {
        // Where it is now, but only the part that showed (a control half
        // scrolled out of view is clicked in its visible half).
        let full = readFrame(el) ?? control.frame
        let frame = full.intersection(control.frame) ?? full
        guard frame.w > 0, frame.h > 0 else {
            throw PanelerError(.moveFailed, "\"\(control.label)\" has no size on screen, so there's nothing to click.")
        }
        if let window = uiState.window(control.window) { AXUIElementPerformAction(window, kAXRaiseAction as CFString) }
        try bringToFront(control.pid, app: control.app)
        let point = CGPoint(x: frame.midX, y: frame.midY)
        // Only click when the control's own app is what's under that point:
        // another window on top would get the click.
        var hit: AXUIElement?
        var hitPid: pid_t = 0
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, timeout)
        if AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, let hit {
            AXUIElementGetPid(hit, &hitPid)
        }
        guard hitPid == control.pid else {
            throw PanelerError(.moveFailed, "Another window covers \"\(control.label)\" in \(control.app), so Paneler didn't click.",
                               hint: "Bring \(control.app)'s window to the front, or press it without --click.")
        }
        let back = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            e?.flags = []
            e?.post(tap: .cghidEventTap)
        }
        if let back {
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: back, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
    }

    public func type(_ text: String, pid: Int32) throws {
        try requireTrust()
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "The app"
        try bringToFront(pid, app: name)
        let source = CGEventSource(stateID: .hidSystemState)
        func key(_ code: CGKeyCode) {
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                e?.flags = []
                e?.post(tap: .cghidEventTap)
            }
        }
        for ch in text {
            switch ch {
            case "\n", "\r", "\r\n": key(36) // Return
            case "\t": key(48) // Tab
            default:
                let units = Array(String(ch).utf16)
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    e?.post(tap: .cghidEventTap)
                }
            }
        }
    }

    /// Makes the app the one in front (keystrokes and clicks go to the app in
    /// front), and waits until macOS says it is. On macOS 27.2 neither
    /// setting AXFrontmost nor NSRunningApplication's activate does it alone
    /// (measured on a Mac mini); AXFrontmost followed by activate does.
    /// `allWindows: false` raises only the app's main window, not all of them.
    func bringToFront(_ pid: pid_t, app name: String, allWindows: Bool = true) throws {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, timeout)
        // Accessibility can name no app while a browser is in front, so the
        // workspace's frontmost app is asked then.
        func front() -> pid_t {
            var p: pid_t = 0
            if let a = copy(system, kAXFocusedApplicationAttribute) { AXUIElementGetPid(a as! AXUIElement, &p) }
            return p != 0 ? p : Self.frontmost()?.processIdentifier ?? 0
        }
        if front() == pid { return }
        // The order matters: AXFrontmost first, then activate. Measured on
        // macOS 27.2 with Dia in front, each one alone leaves Dia in front,
        // and the pair brings the app forward every time.
        AXUIElementSetAttributeValue(element(app: pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let activate: @MainActor () -> Void = {
            _ = NSRunningApplication(processIdentifier: pid)?.activate(options: allWindows ? [.activateAllWindows] : [])
        }
        if Thread.isMainThread { MainActor.assumeIsolated(activate) } else { DispatchQueue.main.sync { MainActor.assumeIsolated(activate) } }
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            if front() == pid { return }
            Thread.sleep(forTimeInterval: 0.02)
        }
        throw PanelerError(.notAvailable, "\(name) didn't come to the front, so Paneler didn't type or click into another app.",
                           hint: "Click \(name)'s window, then try again.")
    }
}

/// One walk down a window's Accessibility tree, collecting its controls.
struct Walk {
    let app: String
    let bundleID: String?
    let pid: pid_t
    let window: UInt32
    let prefix: String
    let deadline: Date
    var found: [UIControl] = []
    var elements: [String: AXUIElement] = [:]
    var visited = 0
    var truncated = false

    static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXChildrenAttribute,
        "AXPlaceholderValue", kAXHelpAttribute, "AXHidden",
    ] as [String]

    /// Controls whose insides are part of them: a button's icon, a link's text.
    static let leaves: Set<String> = [
        "button", "link", "checkbox", "radio", "tab", "popup", "menu-button", "text-field", "search-field",
        "text-area", "combo-box", "slider", "disclosure", "color-well", "image", "text",
    ]

    /// Containers whose children past their edges are scrolled out of view.
    static let clipping: Set<String> = ["AXScrollArea", "AXWebArea", "AXList", "AXTable", "AXOutline", "AXBrowser"]

    init(app: String, bundleID: String?, pid: pid_t, window: UInt32, prefix: String, deadline: Date) {
        self.app = app
        self.bundleID = bundleID
        self.pid = pid
        self.window = window
        self.prefix = prefix
        self.deadline = deadline
    }

    mutating func visit(_ el: AXUIElement, path: [Int], clip: Rect, depth: Int, system: MacWindowSystem) {
        guard !truncated else { return }
        visited += 1
        if visited > MacWindowSystem.maxNodes || (visited % 64 == 0 && Date() > deadline) {
            truncated = true
            return
        }
        let v = Self.read(el)
        if v.hidden { return }
        var clip = clip
        if let frame = v.frame, frame.w > 0, frame.h > 0 {
            // Wholly outside what shows: none of it can be clicked.
            guard let visible = frame.intersection(clip) else { return }
            if Self.clipping.contains(v.role) { clip = visible }
            if let kind = UIControl.kind(role: v.role, subrole: v.subrole), visible.w >= 2, visible.h >= 2 {
                var actions: [String] = []
                var counts = true
                if UIControl.pressOnlyRoles.contains(v.role) {
                    actions = Self.actions(el)
                    counts = actions.contains(kAXPressAction as String)
                }
                if counts {
                    let id = "\(prefix)/\(path.map(String.init).joined(separator: "."))"
                    var label = v.label
                    if label.isEmpty, !v.children.isEmpty { label = Self.innerText(v.children) }
                    found.append(UIControl(
                        id: id, kind: kind, role: v.role, subrole: v.subrole, label: label,
                        value: UIControl.textKinds.contains(kind) || ["checkbox", "radio", "slider", "popup"].contains(kind) ? v.value : nil,
                        frame: visible, enabled: v.enabled, focused: v.focused, app: app, bundleID: bundleID, pid: pid, window: window,
                        actions: actions.isEmpty ? [kAXPressAction as String] : actions))
                    elements[id] = el
                    if Self.leaves.contains(kind) { return }
                }
            }
        }
        guard depth < 64 else { return }
        var children = v.children
        // Big tables and lists: only the rows on screen.
        if ["AXTable", "AXOutline"].contains(v.role),
           let all = system.copy(el, kAXRowsAttribute) as? [AXUIElement],
           let shown = system.copy(el, kAXVisibleRowsAttribute) as? [AXUIElement] {
            let rows = Set(all.map { CFHash($0) }), visibleRows = Set(shown.map { CFHash($0) })
            children = children.filter { !rows.contains(CFHash($0)) || visibleRows.contains(CFHash($0)) }
        }
        for (i, child) in children.enumerated() {
            visit(child, path: path + [i], clip: clip, depth: depth + 1, system: system)
        }
    }

    struct Values {
        var role = ""
        var subrole: String?
        var label = ""
        var value: String?
        var frame: Rect?
        var enabled = true
        var focused = false
        var hidden = false
        var children: [AXUIElement] = []
    }

    /// Every attribute a walk needs, in one round trip to the app.
    static func read(_ el: AXUIElement) -> Values {
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
              let list = raw as? [AnyObject], list.count == attributes.count else { return Values() }
        func get(_ i: Int) -> AnyObject? {
            let v = list[i]
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
            return v
        }
        func text(_ i: Int) -> String? {
            switch get(i) {
            case let s as String: let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t
            case let n as NSNumber: return n.stringValue
            default: return nil
            }
        }
        var out = Values()
        out.role = (get(0) as? String) ?? ""
        out.subrole = get(1) as? String
        let value = text(4)
        out.value = value.map { $0.count > 200 ? String($0.prefix(200)) + "…" : $0 }
        out.label = text(2) ?? text(3) ?? text(10) ?? text(11) ?? ""
        // A pop-up button's title is what it shows.
        if out.label.isEmpty, out.role == "AXPopUpButton" || out.role == "AXMenuButton" { out.label = value ?? "" }
        var p = CGPoint.zero, s = CGSize.zero
        if let pv = get(5), let sv = get(6), CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID(),
           AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s) {
            out.frame = Rect(x: p.x, y: p.y, w: s.width, h: s.height)
        }
        out.enabled = (get(7) as? Bool) ?? true
        out.focused = (get(8) as? Bool) ?? false
        out.children = (get(9) as? [AXUIElement]) ?? []
        out.hidden = (get(12) as? Bool) ?? false
        return out
    }

    static func actions(_ el: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(el, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    /// The words inside an unlabeled control (a web link's text), a few levels down.
    static func innerText(_ children: [AXUIElement]) -> String {
        var words: [String] = []
        var queue = children.map { ($0, 0) }
        var seen = 0
        while !queue.isEmpty, seen < 12, words.joined(separator: " ").count < 80 {
            let (el, depth) = queue.removeFirst()
            seen += 1
            let v = read(el)
            if v.role == "AXStaticText", let t = v.value ?? (v.label.isEmpty ? nil : v.label) { words.append(t) }
            else if !v.label.isEmpty, v.role == "AXImage" { words.append(v.label) }
            if depth < 3 { queue += v.children.map { ($0, depth + 1) } }
        }
        return words.joined(separator: " ")
    }
}
