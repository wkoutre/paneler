// A plain resizable window for scripts/e2e-live.py to move, so the live test
// never touches a real app's windows. Quits when its parent test does (stdin
// closes) or after ten minutes. It holds a few controls for the `paneler ui`
// and keyboard hints checks: "Press Me" and "Reset" change the window's title
// (which `paneler windows list` reads back), a "Notes" field and a
// "Remember" checkbox.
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

window.makeKeyAndOrderFront(nil)
app.activate()
DispatchQueue.global().async {
    while let _ = readLine() {}
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 600) { exit(0) }
app.run()
