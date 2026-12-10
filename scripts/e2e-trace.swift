// Records where a window really is on screen while Paneler moves it, for the
// snap animation checks in scripts/e2e-live.py: it asks the window server for
// the window's bounds about every millisecond and prints one JSON line
// {"t": seconds, "x", "y", "w", "h"} each time they change. Reading bounds
// needs no permission and touches nothing.
//   paneler-e2e-trace --window <id> --seconds <s>
import CoreGraphics
import Foundation
import QuartzCore

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

guard let id = argument("--window").flatMap(UInt32.init), let seconds = argument("--seconds").flatMap(Double.init) else {
    FileHandle.standardError.write("usage: paneler-e2e-trace --window <id> --seconds <s>\n".data(using: .utf8)!)
    exit(2)
}

func bounds() -> CGRect? {
    guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
          let info = list.first, let b = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
    return CGRect(dictionaryRepresentation: b)
}

let start = CACurrentMediaTime()
var last: CGRect?
// Ready: the caller starts the move after reading this line.
print("{\"ready\": true}")
fflush(stdout)
while CACurrentMediaTime() - start < seconds {
    if let b = bounds(), b != last {
        last = b
        print(String(format: "{\"t\": %.4f, \"x\": %.1f, \"y\": %.1f, \"w\": %.1f, \"h\": %.1f}",
                     CACurrentMediaTime() - start, b.minX, b.minY, b.width, b.height))
        fflush(stdout)
    }
    usleep(1000)
}
