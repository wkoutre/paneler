// Shared by scripts/e2e-drag.swift and scripts/e2e-key.swift (put in front of
// each when e2e-live.py compiles it): the live test's posted mouse and key events must only
// ever reach its own test window, never a real app's (a drag once landed in
// the browser in front on a test Mac, because the test window hadn't come to
// the front). Each tool brings the test app to the front and refuses, exit 3,
// unless it is really there.
import AppKit
import ApplicationServices
import Foundation

/// The value after `name` on the command line, as a process id.
func pidArgument(_ name: String) -> pid_t? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return pid_t(a[i + 1])
}

func refuse(_ why: String) -> Never {
    FileHandle.standardError.write("refusing: \(why)\n".data(using: .utf8)!)
    exit(3)
}

/// The app macOS sends key presses to now. Accessibility can name no app
/// while a browser is in front, so the workspace is asked then (after a turn
/// of the run loop, which is how its answer stays current in a tool).
func frontPid() -> pid_t {
    let system = AXUIElementCreateSystemWide()
    var app: CFTypeRef?
    var pid: pid_t = 0
    if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &app) == .success, let app {
        AXUIElementGetPid(app as! AXUIElement, &pid)
    }
    if pid != 0 { return pid }
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    return NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
}

/// The app whose window is under a global top-left point.
func owner(at p: CGPoint) -> pid_t {
    var hit: AXUIElement?
    var pid: pid_t = 0
    if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success, let hit {
        AXUIElementGetPid(hit, &pid)
    }
    return pid
}

/// Makes `pid` the app in front with its first window raised; false if
/// macOS didn't within two seconds. On macOS 27.2 neither AXFrontmost nor
/// NSRunningApplication's activate does it alone; AXFrontmost, then
/// activate, does (measured with Dia in front).
func bringToFront(_ pid: pid_t) -> Bool {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    _ = NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
    var windows: CFTypeRef?
    if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success,
       let first = (windows as? [AXUIElement])?.first {
        AXUIElementPerformAction(first, kAXRaiseAction as CFString)
    }
    for _ in 0..<100 {
        if frontPid() == pid { return true }
        usleep(20_000)
    }
    return false
}
