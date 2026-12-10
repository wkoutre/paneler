// Drags with the mouse the way a person does, for scripts/e2e-live.py: button
// down at the first point, moves to the second in small steps, button up.
// `--shift` holds Shift during the drag (it rides on each event's flags, as a
// held key does). Points are global top-left points, as `paneler` reports them.
// `--pid` is the test window's process: the drag brings it to the front and
// refuses (exit 3) unless its window is what's under the first point.
//   (e2e-live.py compiles it with scripts/e2e-guard.swift put in front)
//   .build/paneler-e2e-drag 700 212 760 1079 --pid 4242 [--shift]
import CoreGraphics
import Foundation
// bringToFront, owner(at:), refuse: scripts/e2e-guard.swift

var rest = Array(CommandLine.arguments.dropFirst())
if let i = rest.firstIndex(of: "--pid"), i + 1 < rest.count { rest.removeSubrange(i...(i + 1)) }
let args = rest.filter { !$0.hasPrefix("--") }.compactMap(Double.init)
guard args.count == 4, let target = pidArgument("--pid") else {
    FileHandle.standardError.write("usage: paneler-e2e-drag x0 y0 x1 y1 --pid <test window pid> [--shift]\n".data(using: .utf8)!)
    exit(64)
}
let flags: CGEventFlags = CommandLine.arguments.contains("--shift") ? .maskShift : []
let from = CGPoint(x: args[0], y: args[1]), to = CGPoint(x: args[2], y: args[3])
guard bringToFront(target) else { refuse("the test window didn't come to the front") }
guard owner(at: from) == target else { refuse("another app's window is under \(from)") }

func post(_ type: CGEventType, _ at: CGPoint) {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
}

post(.mouseMoved, from)
usleep(100_000)
post(.leftMouseDown, from)
usleep(150_000)
let steps = 40
for i in 1...steps {
    let t = Double(i) / Double(steps)
    post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
    usleep(15_000)
}
// Rest at the drop point, as a hand does, so the outline shows before letting go.
usleep(250_000)
post(.leftMouseUp, to)
