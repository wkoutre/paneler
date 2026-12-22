// Prototype for folder jumping: reads the Open and Save windows other apps
// show, sends them to a folder, and says how it checked that they got there.
// Built with: swiftc -O scripts/dialog-probe.swift -o /tmp/dialog-probe
//
//   dialog-probe find [pid]          every Open/Save window on screen, as JSON lines
//   dialog-probe dump <pid> [depth]  the Accessibility tree of the app's dialog
//   dialog-probe finder              each Finder window and every way its folder could be read
//   dialog-probe jump <pid> <folder> sends the app's dialog to the folder
//
// Needs Accessibility. It never presses Save, Open or Cancel.
import AppKit
import ApplicationServices
import Foundation

func copy(_ el: AXUIElement, _ a: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, a as CFString, &v) == .success ? v : nil
}
func str(_ el: AXUIElement, _ a: String) -> String? {
    guard let v = copy(el, a) else { return nil }
    if let s = v as? String { return s }
    if let u = v as? URL { return u.absoluteString }
    return nil
}
func kids(_ el: AXUIElement) -> [AXUIElement] { (copy(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func frame(_ el: AXUIElement) -> CGRect? {
    var p = CGPoint.zero, s = CGSize.zero
    guard let a = copy(el, kAXPositionAttribute), let b = copy(el, kAXSizeAttribute),
          AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
}
func names(_ el: AXUIElement) -> [String] {
    var n: CFArray?
    return AXUIElementCopyAttributeNames(el, &n) == .success ? (n as? [String]) ?? [] : []
}
func describe(_ el: AXUIElement) -> String {
    var out = str(el, kAXRoleAttribute) ?? "?"
    for a in [kAXSubroleAttribute, kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
              kAXURLAttribute, kAXDocumentAttribute, kAXFilenameAttribute] as [String] {
        if let v = str(el, a), !v.isEmpty { out += " \(a)=\"\(v.prefix(120))\"" }
    }
    if let f = frame(el) { out += " [\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))]" }
    return out
}
func walk(_ el: AXUIElement, depth: Int, max: Int, _ visit: (AXUIElement, Int) -> Bool) {
    guard visit(el, depth), depth < max else { return }
    for k in kids(el) { walk(k, depth: depth + 1, max: max, visit) }
}
func first(_ el: AXUIElement, max: Int = 12, where test: (AXUIElement) -> Bool) -> AXUIElement? {
    var queue = [(el, 0)], seen = 0
    while !queue.isEmpty, seen < 4000 {
        let (e, d) = queue.removeFirst()
        seen += 1
        if test(e) { return e }
        if d < max { queue += kids(e).map { ($0, d + 1) } }
    }
    return nil
}
func app(_ pid: pid_t) -> AXUIElement {
    let el = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(el, 1)
    return el
}

struct Dialog { var element: AXUIElement; var kind: String; var how: String }

/// The app's Open and Save windows: windows, or sheets on its windows.
func dialogs(_ pid: pid_t) -> [Dialog] {
    var found: [Dialog] = []
    func look(_ el: AXUIElement) {
        let id = str(el, kAXIdentifierAttribute) ?? ""
        if id.contains("open-panel") { found.append(Dialog(element: el, kind: "open", how: "identifier \(id)")); return }
        if id.contains("save-panel") { found.append(Dialog(element: el, kind: "save", how: "identifier \(id)")); return }
        // No identifier: the panel's own Cancel and OK buttons beside a "where" pop-up.
        if first(el, max: 4, where: { (str($0, kAXIdentifierAttribute) ?? "") == "saveAsNameTextField" }) != nil {
            found.append(Dialog(element: el, kind: "save", how: "saveAsNameTextField"))
        }
    }
    for w in (copy(app(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
        let before = found.count
        for k in kids(w) where str(k, kAXRoleAttribute) == "AXSheet" { look(k) }
        if found.count == before { look(w) }
    }
    return found
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
    }
}

/// Like Paneler's bringToFront: AXFrontmost, then activate.
func bringToFront(_ pid: pid_t) -> Bool {
    func front() -> pid_t {
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        return NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    }
    if front() == pid { return true }
    AXUIElementSetAttributeValue(app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    _ = NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    for _ in 0..<100 where front() != pid { usleep(10_000) }
    return front() == pid
}

/// Keys go to whatever is in front, so check again right before each one.
func stillFront(_ pid: pid_t) {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { fail("another app came to the front; no key sent") }
}

func wait(_ seconds: Double, _ test: () -> Bool) -> Double? {
    let start = Date()
    repeat {
        if test() { return Date().timeIntervalSince(start) * 1000 }
        usleep(10_000)
    } while Date().timeIntervalSince(start) < seconds
    return nil
}

/// What the dialog says about where it is: its pop-ups, and the URLs its rows show.
func whereabouts(_ d: AXUIElement) -> [String: Any] {
    var popups: [String] = [], urls: [String] = [], texts: [String] = []
    walk(d, depth: 0, max: 14) { el, _ in
        let role = str(el, kAXRoleAttribute)
        if role == "AXPopUpButton", let v = str(el, kAXValueAttribute) ?? str(el, kAXTitleAttribute) { popups.append(v) }
        if urls.count < 6, let u = str(el, kAXURLAttribute) { urls.append(u) }
        if texts.count < 40, role == "AXTextField" || role == "AXStaticText", let v = str(el, kAXValueAttribute), !v.isEmpty { texts.append(v) }
        return true
    }
    return ["popups": popups, "urls": urls, "texts": texts]
}

func emit(_ o: [String: Any]) {
    let d = try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])
    print(String(data: d, encoding: .utf8)!)
}
func fail(_ why: String) -> Never { emit(["ok": false, "why": why]); exit(1) }

guard AXIsProcessTrusted() else { fail("no Accessibility for this process") }
let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "find":
    let pids = args.count > 1 ? [pid_t(args[1])!] : NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }.map(\.processIdentifier)
    for pid in pids {
        for d in dialogs(pid) {
            let f = frame(d.element) ?? .zero
            emit(["pid": Int(pid), "app": NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?", "kind": d.kind, "how": d.how,
                  "frame": "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"])
        }
    }
case "dump":
    guard args.count > 1, let pid = pid_t(args[1]) else { fail("dump <pid> [depth]") }
    let depth = args.count > 2 ? Int(args[2]) ?? 12 : 12
    let roots = dialogs(pid).map(\.element)
    for r in roots.isEmpty ? ((copy(app(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? []) : roots {
        walk(r, depth: 0, max: depth) { el, d in print(String(repeating: "  ", count: d) + describe(el)); return true }
    }
case "finder":
    guard let f = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { fail("no Finder") }
    for w in (copy(app(f.processIdentifier), kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
        var o: [String: Any] = ["window": describe(w), "attributes": names(w)]
        for a in ["AXDocument", "AXURL", "AXProxy"] {
            guard let v = copy(w, a) else { continue }
            if CFGetTypeID(v) == AXUIElementGetTypeID() {
                let p = v as! AXUIElement
                o[a] = describe(p)
                o[a + "Attributes"] = names(p)
            } else { o[a] = "\(v)" }
        }
        var urls: [String] = []
        walk(w, depth: 0, max: 14) { el, d in
            if urls.count < 25, let u = str(el, kAXURLAttribute) { urls.append("\(d) \(str(el, kAXRoleAttribute) ?? "?") \(u)") }
            return urls.count < 25
        }
        o["urls"] = urls
        emit(o)
    }
case "jump":
    guard args.count > 2, let pid = pid_t(args[1]) else { fail("jump <pid> <folder>") }
    let folder = args[2]
    guard let d = dialogs(pid).first else { fail("no Open or Save window found") }
    let name = first(d.element, where: { (str($0, kAXIdentifierAttribute) ?? "") == "saveAsNameTextField" })
    let nameBefore = name.flatMap { str($0, kAXValueAttribute) }
    let start = Date()
    guard bringToFront(pid) else { fail("the app didn't come to the front") }
    let frontMs = Date().timeIntervalSince(start) * 1000
    stillFront(pid)
    key(5, [.maskCommand, .maskShift]) // ⌘⇧G
    // The "Go to Folder" field: a sheet on the dialog, or a window of its own.
    var field: AXUIElement?
    let opened = wait(2) {
        let roots = [d.element] + ((copy(app(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? [])
        for r in roots {
            field = first(r, max: 5, where: { (str($0, kAXIdentifierAttribute) ?? "") == "PathTextField" })
            if field != nil { return true }
        }
        return false
    }
    guard let field, let opened else { fail("Go to Folder didn't open within 2 s") }
    let set = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, folder as CFString)
    let took = wait(1) { str(field, kAXValueAttribute) == folder }
    guard set == .success, took != nil else { stillFront(pid); key(53); fail("the path didn't go in (AXError \(set.rawValue), shows \(str(field, kAXValueAttribute) ?? "nothing"))") }
    stillFront(pid)
    key(36) // Return
    guard let closed = wait(3, { str(field, kAXRoleAttribute) == nil }) else { fail("Go to Folder stayed open after Return") }
    let total = Date().timeIntervalSince(start) * 1000
    usleep(500_000)
    emit(["ok": true, "kind": d.kind, "how": d.how, "ms": Int(total), "frontMs": Int(frontMs), "sheetMs": Int(opened), "closeMs": Int(closed),
          "nameBefore": nameBefore ?? "", "nameAfter": name.flatMap { str($0, kAXValueAttribute) } ?? "",
          "now": dialogs(pid).first.map { whereabouts($0.element) } ?? [:]])
default:
    fail("use find, dump, finder or jump")
}
