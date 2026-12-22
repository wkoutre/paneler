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
        static let columnView = "ColumnView"
        static let finderViews: Set<String> = ["ListView", "IconView", "GalleryView", columnView]
    }

    /// How long an app gets to answer in full, while it is busy: Finder
    /// often is for a moment after a click.
    private static let patience: TimeInterval = 1.5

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
                let found = try answered(front, front: true)
                if !found.isEmpty { return found }
            }
            // Every app is asked once: one that hangs mustn't hold up the rest.
            return Self.apps(matching: nil).filter { $0.processIdentifier != getpid() }.flatMap { dialogs(of: $0, front: false) }
        }
        return try apps.filter { $0.processIdentifier != getpid() }
            .flatMap { try answered($0, front: $0.processIdentifier == front?.processIdentifier) }
    }

    private func answered(_ app: NSRunningApplication, front: Bool) throws -> [FileDialog] {
        if let found = slow.settled(within: Self.patience, { dialogs(of: app, front: front) }) { return found }
        throw PanelerError(.noDialog, "\(app.localizedName ?? "The app") was too busy to say whether it shows an Open or Save window.", hint: "Try again.")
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
        let pid = dialog.pid
        let all = slow.settled(within: Self.patience, { panels(pid) }) ?? []
        // Exactly the window that was found: never another one of the app's.
        guard let panel = all.first(where: { $0.kind == dialog.kind && readFrame($0.element) == dialog.frame }) else {
            throw PanelerError(.noDialog, "\(dialog.app)'s Open or Save window closed or moved.", hint: "Try again.")
        }
        try bringToFront(pid, app: dialog.app, allWindows: false)
        try focus(panel, pid: pid, app: dialog.app)

        // Go to Folder opens over the window, or as a window of its own.
        func pathField(in roots: [AXUIElement]) -> AXUIElement? {
            for root in roots {
                if let f = first(in: root, depth: 5, most: 400, where: { self.text($0, kAXIdentifierAttribute) == ID.path }) { return f }
            }
            return nil
        }
        func anyPathField() -> AXUIElement? {
            pathField(in: [panel.element] + ((copy(element(app: pid), kAXWindowsAttribute) as? [AXUIElement]) ?? []))
        }
        var field = pathField(in: [panel.element])
        if field == nil {
            // One already open elsewhere in the app belongs to another window.
            guard anyPathField() == nil else {
                throw PanelerError(.dialogFailed, "\(dialog.app) already has Go to Folder open.", hint: "Close it, then try again.")
            }
            try press(Self.keyCode(for: "g", fallback: CGKeyCode(kVK_ANSI_G)), [.maskCommand, .maskShift], in: pid, app: dialog.app)
            _ = wait(2) { field = anyPathField(); return field != nil }
        }
        guard let field else {
            throw PanelerError(.dialogFailed, "\(dialog.app)'s window didn't open Go to Folder.", hint: "Try again, or press ⌘⇧G in it yourself.")
        }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, folder as CFString)
        guard wait(1, { self.text(field, kAXValueAttribute)?.precomposedStringWithCanonicalMapping == folder.precomposedStringWithCanonicalMapping }) else {
            closeGoTo(field, pid: pid, app: dialog.app)
            throw PanelerError(.dialogFailed, "\(dialog.app)'s window didn't take the folder.")
        }
        try press(CGKeyCode(kVK_Return), [], in: pid, app: dialog.app, field: field)
        guard wait(3, { self.isGone(field) }) else {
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

    /// Escape, only while Go to Folder has the keyboard: with it gone, Escape
    /// would cancel the person's Open or Save window.
    private func closeGoTo(_ field: AXUIElement, pid: pid_t, app: String) {
        try? press(CGKeyCode(kVK_Escape), [], in: pid, app: app, field: field)
    }

    /// Gone, and not just slow to answer.
    private func isGone(_ el: AXUIElement) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &v) == .invalidUIElement
    }

    /// Keys go to the app's focused window, so an app with several windows
    /// gets the one with the dialog in front first.
    private func focus(_ panel: Panel, pid: pid_t, app: String) throws {
        let appElement = element(app: pid)
        func focused() -> Bool {
            guard let v = copy(appElement, kAXFocusedWindowAttribute) else { return false }
            return CFEqual(v, panel.element) || CFEqual(v, panel.host)
        }
        if focused() { return }
        AXUIElementPerformAction(panel.host, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(panel.host, kAXMainAttribute as CFString, kCFBooleanTrue)
        guard wait(0.5, focused) else {
            throw PanelerError(.dialogFailed, "\(app)'s Open or Save window isn't its front window.", hint: "Click the window, then try again.")
        }
    }

    /// One key press, only while the app is in front, since keys go to
    /// whichever is. With `field`, only while that field has the keyboard:
    /// without it, Return would press Open or Save, and Escape Cancel.
    private func press(_ code: CGKeyCode, _ flags: CGEventFlags, in pid: pid_t, app: String, field: AXUIElement? = nil) throws {
        guard Self.frontmost()?.processIdentifier == pid else {
            throw PanelerError(.dialogFailed, "Another app came to the front, so Paneler stopped before typing.", hint: "Try again with \(app) in front.")
        }
        if let field {
            guard wait(0.3, { self.copy(self.element(app: pid), kAXFocusedUIElementAttribute).map { CFEqual($0, field) } ?? false }) else {
                throw PanelerError(.dialogFailed, "Go to Folder in \(app) lost the keyboard, so Paneler stopped before typing.", hint: "Try again.")
            }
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
        guard let id else {
            return slow.settled(within: Self.patience) { windows(of: finder, id: nil) } ?? windows(of: finder, id: nil)
        }
        // A window the screen shows is one Finder has: ask until it says so.
        let found = slow.settled(within: Self.patience, { windows(of: finder, id: id) }) { !$0.isEmpty || !Self.isOnScreen(id) }
        guard let found else {
            throw PanelerError(.noFolder, "Finder was too busy to say which folder its window shows.", hint: "Try again.")
        }
        return found
    }

    private static func isOnScreen(_ window: UInt32) -> Bool {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]]
        return list?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    private func windows(of finder: NSRunningApplication, id: UInt32?) -> [FinderWindow] {
        elements(of: element(app: finder.processIdentifier)).compactMap { w in
            // Without a number there's no telling which window was clicked.
            guard let number = Self.number(of: w), id == nil || number == id,
                  (copy(w, kAXMinimizedAttribute) as? Bool) != true else { return nil }
            var now = read(finderWindow: w, number: number)
            guard id != nil else { return now }
            // The click that named this window can also have changed its
            // folder (the sidebar, a tab): read until two reads agree.
            for _ in 0..<8 {
                Thread.sleep(forTimeInterval: 0.1)
                let again = read(finderWindow: w, number: number)
                if again == now { break }
                now = again
            }
            return (copy(w, kAXMinimizedAttribute) as? Bool) == true ? nil : now
        }
    }

    /// The parts used (macOS 27.2): window › split group › split group, which
    /// holds the file view, by identifier, and the path bar, a list of static
    /// texts with their folders' URLs. The sidebar is outside the inner group.
    private func read(finderWindow w: AXUIElement, number: UInt32) -> FinderWindow {
        var out = FinderWindow(id: number, title: text(w, kAXTitleAttribute) ?? "")
        func split(_ el: AXUIElement) -> AXUIElement? { children(el).first { text($0, kAXRoleAttribute) == kAXSplitGroupRole } }
        guard let content = split(w).flatMap(split) else { return out }
        for list in children(content) where text(list, kAXRoleAttribute) == kAXListRole {
            let places = children(list).compactMap { el -> FinderWindow.Place? in
                let name = text(el, kAXValueAttribute) ?? ""
                // iCloud Drive is the one folder Finder gives no address for.
                guard let path = path(el) ?? (name == FolderPath.name(FolderPath.iCloudDrive) ? FolderPath.iCloudDrive : nil) else { return nil }
                return FinderWindow.Place(name, path)
            }
            // The scope bar in a search is a list too, without folders.
            if out.pathBar?.isEmpty ?? true { out.pathBar = places }
        }
        guard let view = first(in: content, depth: 3, most: 60, where: { ID.finderViews.contains(self.text($0, kAXIdentifierAttribute) ?? "") }) else { return out }
        out.columns = text(view, kAXIdentifierAttribute) == ID.columnView
        if out.needsItems { out.items = items(in: view, columns: out.columns) }
        return out
    }

    /// Up to 60 of the files and folders a view lists. A folder of thousands
    /// needs no more to tell where it is.
    private func items(in view: AXUIElement, columns: Bool) -> [String] {
        var roots = [view]
        if columns {
            // One scroll area a column, the disk first; the folder shown is at the end.
            roots = children(view).flatMap(children).filter { text($0, kAXRoleAttribute) == kAXScrollAreaRole }.suffix(3)
        }
        var found: [String] = []
        for root in roots {
            // Depth first: row by row, so a list of thousands is read from its top.
            var stack = [root], visited = 0, here = 0
            while let el = stack.popLast(), visited < 500, here < 60 {
                visited += 1
                if let p = path(el) { found.append(p); here += 1 } else { stack += children(el).reversed() }
            }
        }
        return found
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
