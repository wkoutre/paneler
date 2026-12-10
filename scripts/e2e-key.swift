// Types letters as real key presses, for scripts/e2e-live.py's keyboard hints
// check. Needs the same Accessibility permission as the terminal running the
// test. Two uses:
//   paneler-e2e-key --front --pid <test window pid>
//       brings the test window to the front (before the hints show);
//   paneler-e2e-key asd --pid <test window pid> --also <Paneler pid>
//       presses A, S, D, refusing (exit 3) unless the app in front is the
//       test window's or Paneler's (whose hints panel takes the keys).
//   (e2e-live.py compiles it with scripts/e2e-guard.swift put in front)
import CoreGraphics
import Foundation

let codes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
]
guard let target = pidArgument("--pid") else { refuse("no --pid") }
if CommandLine.arguments.contains("--front") {
    guard bringToFront(target) else { refuse("the test window didn't come to the front") }
    exit(0)
}
let allowed: Set<pid_t> = [target, pidArgument("--also") ?? target]
guard allowed.contains(frontPid()) else { refuse("keys would go to another app (pid \(frontPid()))") }
let letters = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("--") && Int($0) == nil } ?? ""
let source = CGEventSource(stateID: .hidSystemState)
for ch in letters.lowercased() {
    guard let code = codes[ch] else { fputs("no key for \(ch)\n", stderr); exit(1) }
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
        usleep(30_000)
    }
}
