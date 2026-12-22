import AppKit
import ApplicationServices
import Carbon.HIToolbox
import PanelerCore

/// Folder jumping: finds macOS's own Open and Save windows in other apps,
/// sends them to a folder with the system's Go to Folder (⌘⇧G), and reads
/// which folder Finder's windows show. Uses only the Accessibility permission.
///
/// macOS draws these windows for every app that uses them, with the same
/// identifiers, so there is nothing per app here. An app that draws its own
/// (GIMP, Java apps) has none of them and is never sent a key.
extension MacWindowSystem: DialogSystem {
    /// A dialog, and the window it belongs to (itself, unless it's a sheet).
    private struct Panel {
        var element: AXUIElement
        var host: AXUIElement
        var kind: FileDialog.Kind
    }

    private enum ID {
        static let open = "open-panel", save = "save-panel"
        static let saveName = "saveAsNameTextField"
        /// The field in Go to Folder.
        static let path = "PathTextField"
    }

    // MARK: - Open and Save windows

    public func fileDialogs(pid: Int32?, app: String?) throws -> [FileDialog] {
        try requireTrust()
        let front = Self.frontmost()
        let apps: [NSRunningApplication]
        if let pid {
            apps = [NSRunningApplication(processIdentifier: pid)].compactMap { $0 }
        } else if let app {
            apps = Self.apps(matching: app)
        } else {
            // The app in front first: when it shows one, that is the one meant.
            if let front, front.processIdentifier != getpid() {
                let found = dialogs(of: front, front: true)
                if !found.isEmpty { return found }
            }
            apps = Self.apps(matching: nil)
        }
        return apps.filter { $0.processIdentifier != getpid() }
            .flatMap { dialogs(of: $0, front: $0.processIdentifier == front?.processIdentifier) }
    }

    private func dialogs(of app: NSRunningApplication, front: Bool) -> [FileDialog] {
        panels(app.processIdentifier).compactMap { p in
            readFrame(p.element).map {
                FileDialog(pid: app.processIdentifier, app: app.localizedName ?? app.bundleIdentifier ?? "?",
                           bundleID: app.bundleIdentifier, kind: p.kind, frame: $0, front: front)
            }
        }
    }

    private func panels(_ pid: pid_t) -> [Panel] {
        var found: [Panel] = []
        for w in (copy(element(app: pid), kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            let sheets = children(w).filter { text($0, kAXRoleAttribute) == kAXSheetRole }
            let inSheets = sheets.compactMap { s in kind(of: s).map { Panel(element: s, host: w, kind: $0) } }
            if !inSheets.isEmpty { found += inSheets } else if let k = kind(of: w) { found.append(Panel(element: w, host: w, kind: k)) }
        }
        return found
    }

    private func kind(of el: AXUIElement) -> FileDialog.Kind? {
        let id = text(el, kAXIdentifierAttribute) ?? ""
        if id.contains(ID.open) { return .open }
        if id.contains(ID.save) { return .save }
        return first(in: el, depth: 4, most: 200) { self.text($0, kAXIdentifierAttribute) == ID.saveName } == nil ? nil : .save
    }

    public func send(_ dialog: FileDialog, to folder: String) throws -> Bool {
        try requireTrust()
        let pid = dialog.pid, all = panels(pid)
        guard let panel = all.first(where: { $0.kind == dialog.kind && readFrame($0.element) == dialog.frame }) ?? all.first else {
            throw PanelerError(.noDialog, "\(dialog.app)'s Open or Save window is gone.")
        }
        try bringToFront(pid, app: dialog.app, allWindows: false)
        try focus(panel, pid: pid, app: dialog.app)

        // Go to Folder opens over the window, or as a window of its own.
        func pathField() -> AXUIElement? {
            for root in [panel.element] + ((copy(element(app: pid), kAXWindowsAttribute) as? [AXUIElement]) ?? []) {
                if let f = first(in: root, depth: 5, most: 400, where: { self.text($0, kAXIdentifierAttribute) == ID.path }) { return f }
            }
            return nil
        }
        var field = pathField()
        if field == nil {
            try press(Self.keyCode(for: "g", fallback: CGKeyCode(kVK_ANSI_G)), [.maskCommand, .maskShift], in: pid, app: dialog.app)
            _ = wait(2) { field = pathField(); return field != nil }
        }
        guard let field else {
            throw PanelerError(.dialogFailed, "\(dialog.app)'s window didn't open Go to Folder.", hint: "Try again, or press ⌘⇧G in it yourself.")
        }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, folder as CFString)
        guard wait(1, { self.text(field, kAXValueAttribute)?.precomposedStringWithCanonicalMapping == folder.precomposedStringWithCanonicalMapping }) else {
            closeGoTo(field, pid: pid, app: dialog.app)
            throw PanelerError(.dialogFailed, "\(dialog.app)'s window didn't take the folder.")
        }
        try press(CGKeyCode(kVK_Return), [], in: pid, app: dialog.app)
        guard wait(3, { self.text(field, kAXRoleAttribute) == nil }) else {
            closeGoTo(field, pid: pid, app: dialog.app)
            throw PanelerError(.dialogFailed, "\(dialog.app)'s window didn't go to the folder.")
        }
        // The pop-up at the top names the folder the window shows.
        let name = FolderPath.name(folder)
        return wait(0.6) {
            self.first(in: panel.element, depth: 8, most: 400) {
                self.text($0, kAXRoleAttribute) == kAXPopUpButtonRole
                    && (self.text($0, kAXValueAttribute) ?? self.text($0, kAXTitleAttribute)) == name
            } != nil
        }
    }

    /// Escape, only while Go to Folder is still open: with it gone, Escape
    /// would cancel the person's Open or Save window.
    private func closeGoTo(_ field: AXUIElement, pid: pid_t, app: String) {
        guard text(field, kAXRoleAttribute) != nil else { return }
        try? press(CGKeyCode(kVK_Escape), [], in: pid, app: app)
    }

    /// Keys go to the app's focused window, so an app with several windows
    /// gets the one with the dialog in front first.
    private func focus(_ panel: Panel, pid: pid_t, app: String) throws {
        let appElement = element(app: pid)
        func focused() -> Bool {
            // An app that doesn't say (nil) has the dialog as its only front window.
            guard let v = copy(appElement, kAXFocusedWindowAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return true }
            return CFEqual(v, panel.element) || CFEqual(v, panel.host)
        }
        if focused() { return }
        AXUIElementPerformAction(panel.host, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(panel.host, kAXMainAttribute as CFString, kCFBooleanTrue)
        guard wait(0.5, focused) else {
            throw PanelerError(.dialogFailed, "\(app)'s Open or Save window isn't its front window.", hint: "Click the window, then try again.")
        }
    }

    /// One key press, only while the app is in front: keys go to whichever is.
    private func press(_ code: CGKeyCode, _ flags: CGEventFlags, in pid: pid_t, app: String) throws {
        guard Self.frontmost()?.processIdentifier == pid else {
            throw PanelerError(.dialogFailed, "Another app came to the front, so Paneler stopped before typing.", hint: "Try again with \(app) in front.")
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    /// The key that types `character` with ⌘ held on the keyboard layout in
    /// use: G is elsewhere on Dvorak, and ⌘⇧G follows the letter, not the key.
    static func keyCode(for character: String, fallback: CGKeyCode) -> CGKeyCode {
        let read: @MainActor () -> CGKeyCode = {
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            return data.withUnsafeBytes { bytes -> CGKeyCode in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return fallback }
                func types(_ code: CGKeyCode) -> Bool {
                    var dead: UInt32 = 0, length = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8) & 0xFF, UInt32(LMGetKbdType()),
                                                OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
                    return status == noErr && String(utf16CodeUnits: chars, count: length).lowercased() == character
                }
                if types(fallback) { return fallback }
                return (CGKeyCode(0)..<128).first(where: types) ?? fallback
            }
        }
        if Thread.isMainThread { return MainActor.assumeIsolated(read) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(read) }
    }

    // MARK: - Finder

    public func finderWindows(id: UInt32?) throws -> [FinderWindow] {
        try requireTrust()
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return [] }
        return elements(of: element(app: finder.processIdentifier)).compactMap { w in
            // Without a number there's no telling which window was clicked.
            guard let number = Self.number(of: w), id == nil || number == id else { return nil }
            return read(finderWindow: w, number: number)
        }
    }

    private func read(finderWindow w: AXUIElement, number: UInt32) -> FinderWindow {
        var out = FinderWindow(id: number, title: text(w, kAXTitleAttribute) ?? "")
        var queue = [(w, 0)], next = 0
        let deadline = Date().addingTimeInterval(1)
        while next < queue.count, next < 600, out.items.count < 60, Date() < deadline {
            let (el, depth) = queue[next]
            next += 1
            let kids = children(el)
            // The path bar: a row of static texts, each with its folder's URL.
            // The items' names are fields or images, never a run of these.
            let texts = kids.filter { text($0, kAXRoleAttribute) == kAXStaticTextRole }
            let paths = texts.compactMap(path)
            if !paths.isEmpty, paths.count == texts.count, Self.isTrail(paths) {
                out.pathBar = paths
                continue
            }
            for kid in kids {
                if let p = path(kid) {
                    out.items.append(p)
                    if (copy(kid, kAXSelectedAttribute) as? Bool) == true { out.selected.append(p) }
                } else if depth < 9 {
                    queue.append((kid, depth + 1))
                }
            }
        }
        return out
    }

    /// Each path is inside the one before it.
    static func isTrail(_ paths: [String]) -> Bool {
        zip(paths, paths.dropFirst()).allSatisfy { outer, inner in
            inner.hasPrefix(outer.hasSuffix("/") ? outer : outer + "/") || outer == "/"
        }
    }

    private func path(_ el: AXUIElement) -> String? {
        guard let v = copy(el, kAXURLAttribute) else { return nil }
        let url = (v as? URL) ?? (v as? String).flatMap(URL.init(string:))
        guard let url, url.isFileURL else { return nil }
        // Finder can give a file reference URL (file:///.file/id=…).
        return FolderPath.trimmed((url as NSURL).filePathURL?.path ?? url.path)
    }

    // MARK: - Reading

    private func text(_ el: AXUIElement, _ attribute: String) -> String? { copy(el, attribute) as? String }
    private func children(_ el: AXUIElement) -> [AXUIElement] { (copy(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

    /// Breadth first, so a control near the top is found without reading a
    /// long file list.
    private func first(in root: AXUIElement, depth: Int, most: Int, where test: (AXUIElement) -> Bool) -> AXUIElement? {
        var queue = [(root, 0)], next = 0
        while next < queue.count, next < most {
            let (el, d) = queue[next]
            next += 1
            if test(el) { return el }
            if d < depth { queue += children(el).map { ($0, d + 1) } }
        }
        return nil
    }

    private func wait(_ seconds: TimeInterval, _ test: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if test() { return true }
            Thread.sleep(forTimeInterval: 0.01)
        } while Date() < deadline
        return false
    }
}
