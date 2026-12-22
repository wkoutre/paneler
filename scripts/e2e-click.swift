// Clicks a Finder window the live test opened, or closes it, for the folder
// jumping checks in scripts/e2e-live.py. `--window` is that window's number
// (from `paneler folders status`): the click is refused (exit 3) unless that
// exact window is what's under the point, so no other window is ever clicked.
//   (e2e-live.py compiles it with scripts/e2e-guard.swift put in front)
//   .build/paneler-e2e-click 900 600 --window 1234
//   .build/paneler-e2e-click --close --window 1234
import CoreGraphics

guard let number = pidArgument("--window") else { refuse("no --window") }

func windows(_ options: CGWindowListOption) -> [[String: Any]] {
    (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
}
func bounds(_ w: [String: Any]) -> CGRect {
    (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) } ?? .null
}

if CommandLine.arguments.contains("--close") {
    guard let w = windows(.optionAll).first(where: { ($0[kCGWindowNumber as String] as? Int32) == number }),
          let pid = w[kCGWindowOwnerPID as String] as? pid_t else { exit(0) }
    let frame = bounds(w)
    var list: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list)
    for el in (list as? [AXUIElement]) ?? [] {
        var p: CFTypeRef?, s: CFTypeRef?, at = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
              AXValueGetValue(p as! AXValue, .cgPoint, &at), AXValueGetValue(s as! AXValue, .cgSize, &size),
              CGRect(origin: at, size: size) == frame else { continue }
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXCloseButtonAttribute as CFString, &button) == .success, let button {
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        }
        exit(0)
    }
    refuse("no window with that frame to close")
}

let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }.compactMap(Double.init)
guard args.count >= 2 else { refuse("no point") }
let at = CGPoint(x: args[0], y: args[1])
let top = windows([.optionOnScreenOnly, .excludeDesktopElements]).first { ($0[kCGWindowLayer as String] as? Int) == 0 && bounds($0).contains(at) }
guard (top?[kCGWindowNumber as String] as? Int32) == number else { refuse("another window is under \(at)") }
// Something above ordinary windows there (a permission prompt, a menu) isn't in that check.
guard owner(at: at) == (top?[kCGWindowOwnerPID as String] as? pid_t) else { refuse("something else is on top at \(at)") }
for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(80_000)
}
