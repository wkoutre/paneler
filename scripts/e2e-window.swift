// A plain resizable window for scripts/e2e-live.py to move, so the live test
// never touches a real app's windows. Quits when its parent test does (stdin
// closes) or after ten minutes. It holds a few controls for the `paneler ui`
// and keyboard hints checks: "Press Me" and "Reset" change the window's title
// (which `paneler windows list` reads back), a "Notes" field and a
// "Remember" checkbox.
// For the folder jumping checks it takes commands on stdin, one a line: "open",
// "save" and "sheet" show macOS's own Open window, Save window and Save sheet,
// "where" prints the folder the shown one is in, "stall" keeps the app from answering
// for 0.9 s, "cancel" closes it. Nothing is ever opened or saved.
// "panel" and "borderless" put a tool panel or a window with no title bar in
// front, "hide" closes it: windows Accessibility doesn't call standard ones.
//   swiftc scripts/e2e-window.swift -o .build/paneler-e2e-window
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                      styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
window.title = "paneler-e2e"
window.minSize = NSSize(width: 200, height: 150)

final class Target: NSObject {
    @objc func press() { window.title = "paneler-e2e pressed" }
    @objc func reset() { window.title = "paneler-e2e" }
}
let target = Target()
let press = NSButton(title: "Press Me", target: target, action: #selector(Target.press))
let reset = NSButton(title: "Reset", target: target, action: #selector(Target.reset))
let notes = NSTextField(string: "")
notes.placeholderString = "Notes"
let remember = NSButton(checkboxWithTitle: "Remember", target: nil, action: nil)
let stack = NSStackView(views: [press, reset, notes, remember])
stack.orientation = .vertical
stack.alignment = .leading
stack.translatesAutoresizingMaskIntoConstraints = false
window.contentView!.addSubview(stack)
NSLayoutConstraint.activate([
    stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 20),
    stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 20),
    notes.widthAnchor.constraint(equalToConstant: 160),
])

final class Borderless: NSWindow { override var canBecomeKey: Bool { true } }
var extra: NSWindow?
@MainActor func showExtra(_ kind: String) {
    let rect = NSRect(x: 260, y: 260, width: 320, height: 240)
    let w: NSWindow = kind == "panel"
        ? NSPanel(contentRect: rect, styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        : Borderless(contentRect: rect, styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.title = "paneler-e2e \(kind)"
    extra = w
    app.activate()
    w.makeKeyAndOrderFront(nil)
}

var panel: NSSavePanel?
@MainActor func command(_ line: String) {
    switch line {
    case "open", "save", "sheet":
        let p = line == "open" ? NSOpenPanel() : NSSavePanel()
        p.directoryURL = URL(fileURLWithPath: "/Users/Shared")
        p.nameFieldStringValue = "paneler e2e name"
        panel = p
        if line == "sheet" { p.beginSheetModal(for: window) { _ in panel = nil } } else { p.begin { _ in panel = nil } }
    case "where":
        print(panel?.directoryURL?.resolvingSymlinksInPath().path ?? "none")
        fflush(stdout)
    case "stall": Thread.sleep(forTimeInterval: 0.9)
    case "panel", "borderless": showExtra(line)
    case "hide":
        extra?.close()
        extra = nil
        window.makeKeyAndOrderFront(nil)
    case "cancel": panel?.cancel(nil)
    default: break
    }
}

window.makeKeyAndOrderFront(nil)
app.activate()
DispatchQueue.global().async {
    while let line = readLine() { DispatchQueue.main.async { command(line) } }
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 600) { exit(0) }
app.run()
