// Types letters as real key presses, for scripts/e2e-live.py's keyboard hints
// check: `paneler-e2e-key asd` presses A, S, D. Needs the same Accessibility
// permission as the terminal running the test.
//   swiftc scripts/e2e-key.swift -o .build/paneler-e2e-key
import CoreGraphics
import Foundation

let codes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
]
let source = CGEventSource(stateID: .hidSystemState)
for ch in (CommandLine.arguments.dropFirst().first ?? "").lowercased() {
    guard let code = codes[ch] else { fputs("no key for \(ch)\n", stderr); exit(1) }
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
        usleep(30_000)
    }
}
