// A plain resizable window for scripts/e2e-live.py to move, so the live test
// never touches a real app's windows. Quits when its parent test does (stdin
// closes) or after ten minutes.
//   swiftc scripts/e2e-window.swift -o .build/paneler-e2e-window
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400),
                      styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
window.title = "paneler-e2e"
window.minSize = NSSize(width: 200, height: 150)
window.makeKeyAndOrderFront(nil)
app.activate()
DispatchQueue.global().async {
    while let _ = readLine() {}
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 600) { exit(0) }
app.run()
