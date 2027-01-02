import Foundation

/// A global shortcut, written like "ctrl+opt+cmd+1".
///
/// Stored as readable text in paneler.json; registered with Carbon's
/// RegisterEventHotKey, which needs no permission and no event tap. Keys are
/// physical key positions (macOS virtual key codes, US layout names).
public struct Shortcut: Equatable, Hashable, Sendable, CustomStringConvertible {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        // Carbon's values (cmdKey, shiftKey, optionKey, controlKey), so the
        // app can pass `carbonFlags` straight to RegisterEventHotKey.
        public static let command = Modifiers(rawValue: 0x0100)
        public static let shift = Modifiers(rawValue: 0x0200)
        public static let option = Modifiers(rawValue: 0x0800)
        public static let control = Modifiers(rawValue: 0x1000)
    }

    public var modifiers: Modifiers
    /// Canonical key name, e.g. "1", "k", "left", "f5".
    public var key: String

    public var keyCode: UInt32 { Shortcut.keyCodes[key]! }
    public var carbonFlags: UInt32 { modifiers.rawValue }

    /// Parses and checks a shortcut. Throws BAD_SHORTCUT with a reason.
    public init(_ text: String) throws {
        let tokens = text.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .split(separator: "+", omittingEmptySubsequences: false)
            .map(String.init)
        guard !tokens.isEmpty, !tokens.contains("") else {
            throw PanelerError(.badShortcut, "\"\(text)\" isn't a shortcut.", hint: Shortcut.formatHint)
        }
        var mods: Modifiers = []
        var key: String?
        for (i, raw) in tokens.enumerated() {
            if let m = Shortcut.modifierNames[raw] {
                if mods.contains(m) {
                    throw PanelerError(.badShortcut, "\"\(text)\" names \(raw) twice.", hint: Shortcut.formatHint)
                }
                mods.insert(m)
                continue
            }
            let name = Shortcut.keyAliases[raw] ?? raw
            guard Shortcut.keyCodes[name] != nil else {
                if raw == "fn" || raw == "function" {
                    throw PanelerError(.badShortcut, "fn can't be part of a global shortcut on macOS.", hint: Shortcut.formatHint)
                }
                throw PanelerError(.badShortcut, "\"\(raw)\" isn't a key Paneler knows.", hint: Shortcut.formatHint)
            }
            guard key == nil, i == tokens.count - 1 else {
                throw PanelerError(.badShortcut, "\"\(text)\" needs exactly one key, after the modifiers.", hint: Shortcut.formatHint)
            }
            key = name
        }
        guard let key else {
            throw PanelerError(.badShortcut, "\"\(text)\" has no key, only modifiers.", hint: Shortcut.formatHint)
        }
        let isFunctionKey = key.hasPrefix("f") && key.count > 1 && Int(key.dropFirst()) != nil
        if mods.isEmpty && !isFunctionKey {
            throw PanelerError(.badShortcut, "\"\(text)\" has no modifier, so it would take that key from every app.",
                             hint: "Add cmd, ctrl or opt, or use an F key.")
        }
        // macOS 15 and later don't deliver hot keys whose only modifiers are
        // Option and/or Shift (it was a way to sniff typed characters).
        if !mods.isEmpty && mods.isSubset(of: [.option, .shift]) && !isFunctionKey {
            throw PanelerError(.badShortcut, "macOS doesn't allow shortcuts that use only opt and shift.",
                             hint: "Add cmd or ctrl.")
        }
        self.modifiers = mods
        self.key = key
    }

    /// The canonical text: modifiers in macOS's order (⌃⌥⇧⌘), then the key.
    public var description: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("ctrl") }
        if modifiers.contains(.option) { parts.append("opt") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("cmd") }
        parts.append(key)
        return parts.joined(separator: "+")
    }

    /// As macOS menus show it, e.g. "⌃⌥⌘1".
    public var symbols: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + (Shortcut.keySymbols[key] ?? key.uppercased())
    }

    public static let formatHint = "Write modifiers then one key, joined by +, e.g. ctrl+opt+cmd+1 or cmd+shift+left."

    static let modifierNames: [String: Modifiers] = [
        "ctrl": .control, "control": .control, "⌃": .control,
        "opt": .option, "option": .option, "alt": .option, "⌥": .option,
        "shift": .shift, "⇧": .shift,
        "cmd": .command, "command": .command, "⌘": .command,
    ]

    static let keyAliases: [String: String] = [
        "←": "left", "→": "right", "↑": "up", "↓": "down",
        "enter": "return", "↩": "return", "esc": "escape", "backspace": "delete",
        "-": "minus", "=": "equal", "[": "leftbracket", "]": "rightbracket", ";": "semicolon",
        "'": "quote", ",": "comma", ".": "period", "/": "slash", "\\": "backslash", "`": "grave",
        "pgup": "pageup", "pgdn": "pagedown",
    ]

    static let keySymbols: [String: String] = [
        "left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "tab": "⇥", "space": "Space",
        "escape": "⎋", "delete": "⌫", "forwarddelete": "⌦", "home": "↖", "end": "↘", "pageup": "⇞", "pagedown": "⇟",
        "minus": "-", "equal": "=", "leftbracket": "[", "rightbracket": "]", "semicolon": ";", "quote": "'",
        "comma": ",", "period": ".", "slash": "/", "backslash": "\\", "grave": "`",
    ]

    /// macOS virtual key codes (Carbon kVK_*).
    static let keyCodes: [String: UInt32] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
        "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10, "t": 0x11,
        "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "equal": 0x18, "9": 0x19, "7": 0x1A,
        "minus": 0x1B, "8": 0x1C, "0": 0x1D, "rightbracket": 0x1E, "o": 0x1F, "u": 0x20, "leftbracket": 0x21,
        "i": 0x22, "p": 0x23, "return": 0x24, "l": 0x25, "j": 0x26, "quote": 0x27, "k": 0x28, "semicolon": 0x29,
        "backslash": 0x2A, "comma": 0x2B, "slash": 0x2C, "n": 0x2D, "m": 0x2E, "period": 0x2F,
        "tab": 0x30, "space": 0x31, "grave": 0x32, "delete": 0x33, "escape": 0x35,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61, "f7": 0x62, "f8": 0x64,
        "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F, "f13": 0x69, "f14": 0x6B, "f15": 0x71,
        "f16": 0x6A, "f17": 0x40, "f18": 0x4F, "f19": 0x50, "f20": 0x5A,
        "home": 0x73, "pageup": 0x74, "forwarddelete": 0x75, "end": 0x77, "pagedown": 0x79,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
    ]

    /// macOS shortcuts a position shouldn't take, keyed by canonical spelling
    /// (`description`), so any way of writing one matches. Every entry of
    /// `systemShortcutList` must parse (ShortcutTests checks).
    public static let systemShortcuts: [String: String] = Dictionary(
        systemShortcutList.compactMap { text, what in (try? Shortcut(text)).map { ($0.description, what) } },
        uniquingKeysWith: { first, _ in first })

    /// What a shortcut takes from macOS or from every app; nil when it takes
    /// nothing. It still works, so Paneler warns and doesn't refuse.
    public static func systemUse(_ text: String?) -> String? {
        guard let text, let s = try? Shortcut(text), let what = systemShortcuts[s.description] else { return nil }
        return "\(s) is macOS's shortcut for \(what)."
    }

    static let systemShortcutList: [String: String] = [
        "ctrl+left": "Mission Control: move left a space",
        "ctrl+right": "Mission Control: move right a space",
        "ctrl+up": "Mission Control",
        "ctrl+down": "Application windows",
        "cmd+space": "Spotlight",
        "cmd+tab": "App Switcher",
        "cmd+shift+3": "Screenshot",
        "cmd+shift+4": "Screenshot",
        "cmd+shift+5": "Screenshot",
        "ctrl+cmd+q": "Lock Screen",
        "ctrl+cmd+f": "Full screen",
        "ctrl+cmd+space": "Emoji & Symbols",
        "cmd+q": "Quit (every app)",
        "cmd+w": "Close window (every app)",
        "cmd+c": "Copy (every app)",
        "cmd+x": "Cut (every app)",
        "cmd+v": "Paste (every app)",
        "cmd+z": "Undo (every app)",
        "cmd+shift+z": "Redo (every app)",
        "cmd+a": "Select All (every app)",
        "cmd+s": "Save (every app)",
        "cmd+n": "New (every app)",
        "cmd+o": "Open (every app)",
        "cmd+p": "Print (every app)",
        "cmd+f": "Find (every app)",
        "cmd+t": "New Tab (every app)",
        "cmd+h": "Hide (every app)",
        "cmd+m": "Minimize (every app)",
        "cmd+comma": "Settings (every app)",
        "cmd+grave": "Next window of the app",
        "cmd+shift+tab": "App Switcher",
        "opt+cmd+escape": "Force Quit",
        "shift+cmd+q": "Log Out",
        "opt+cmd+space": "Search in Finder",
    ]
}

extension Shortcut {
    /// The shortcut for a key press, as the recorder sees it: macOS virtual key
    /// code plus Carbon-style modifier flags. Throws like `init(_:)` does for
    /// combinations Paneler refuses.
    public init(keyCode: UInt32, modifiers: Modifiers) throws {
        guard let name = Shortcut.keyCodes.first(where: { $0.value == keyCode })?.key else {
            throw PanelerError(.badShortcut, "That key can't be part of a shortcut.", hint: Shortcut.formatHint)
        }
        var text = Shortcut(unchecked: modifiers, key: name).description
        if text.isEmpty { text = name }
        try self.init(text)
    }

    init(unchecked modifiers: Modifiers, key: String) {
        self.modifiers = modifiers
        self.key = key
    }
}
