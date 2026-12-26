import Foundation
import Testing
@testable import PanelerCore

/// Paneler's text size: the sizes, what `paneler text-size` answers, and that
/// this Mac's choice survives everything else local.json is written for.
@Suite struct TextSizeTests {
    @Test func namesAndTitlesAreStable() {
        #expect(TextSize.allCases.map(\.rawValue) == ["small", "default", "large", "larger", "largest"])
        #expect(TextSize.allCases.map(\.title) == ["Small (12 pt)", "Default (13 pt)", "Large (14 pt)", "Larger (16 pt)", "Largest (18 pt)"])
    }

    /// Default is the size the design is drawn for: nothing changes at it.
    @Test func defaultChangesNothing() {
        for length in [1.0, 9, 16, 20, 24, 28, 44, 216, 780] { #expect(TextSize.standard.length(length) == length) }
        #expect(TextSize.standard.window(780, 540, room: nil) == (780, 540))
    }

    @Test func lengthsFollowTheTextInWholePoints() {
        #expect(TextSize.allCases.map { $0.length(28) } == [26, 28, 30, 34, 39])
    }

    /// Windows grow with larger text, stay as drawn for smaller text, and
    /// never pass the screen or shrink under what they were drawn at.
    @Test func windowsGrowUpToTheScreen() {
        #expect(TextSize.small.window(780, 540, room: nil) == (780, 540))
        #expect(TextSize.largest.window(780, 540, room: (1512, 944)) == (1080, 748))
        #expect(TextSize.largest.window(660, 880, room: (1512, 944)) == (914, 944))
        #expect(TextSize.largest.window(780, 540, room: (700, 500)) == (780, 540))
    }

    @Test func getAndSet() throws {
        let (a, home) = agent()
        let first = call(a, "text-size.get")["data"] as? [String: Any]
        #expect(first?["size"] as? String == "default")
        #expect(first?["points"] as? Int == 13)
        let set = call(a, "text-size.set", ["size": .string("larger")])["data"] as? [String: Any]
        #expect(set?["size"] as? String == "larger")
        #expect(set?["points"] as? Int == 16)
        #expect(LocalState.load(from: home).size == .larger)
        // Back to the default leaves no trace in the file.
        _ = call(a, "text-size.set", ["size": .string("default")])
        #expect(LocalState.load(from: home).textSize == nil)
    }

    @Test func anUnknownSizeIsRefusedAndChangesNothing() {
        let (a, home) = agent()
        _ = call(a, "text-size.set", ["size": .string("large")])
        for input: [String: JSONValue] in [["size": .string("enormous")], [:]] {
            let r = call(a, "text-size.set", input)
            #expect(r["ok"] as? Bool == false)
            #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        }
        #expect(LocalState.load(from: home).size == .large)
    }

    /// A window that grew stays on its screen (top left coordinates).
    @Test func aWindowThatGrewMovesBackOnScreen() {
        let screen = Rect(x: 0, y: 30, w: 1920, h: 1050)
        // Settings near the bottom right corner, already grown by its content.
        #expect(Rect(x: 1030, y: 435, w: 1080, h: 780).moved(inside: screen) == Rect(x: 840, y: 300, w: 1080, h: 780))
        // The tour, a little too low.
        #expect(Rect(x: 630, y: 123, w: 914, h: 974).moved(inside: screen) == Rect(x: 630, y: 106, w: 914, h: 974))
        // On screen already: left where it is.
        #expect(Rect(x: 520, y: 133, w: 1080, h: 780).moved(inside: screen) == Rect(x: 520, y: 133, w: 1080, h: 780))
        // Taller than the screen: the title bar stays in reach.
        #expect(Rect(x: 10, y: 200, w: 500, h: 1200).moved(inside: screen).y == 30)
    }

    /// Choosing and leaving a sync folder rewrites the same file.
    @Test func theSyncFolderLeavesItAlone() {
        let (a, home) = agent()
        _ = call(a, "text-size.set", ["size": .string("largest")])
        let synced = tempHome()
        _ = call(a, "sync.folder.set", ["path": .string(synced.path)])
        #expect(LocalState.load(from: home) == LocalState(settingsFolder: synced.path, textSize: .largest))
        _ = call(a, "text-size.set", ["size": .string("small")])
        #expect(LocalState.load(from: home).settingsFolder == synced.path)
        _ = call(a, "sync.folder.reset")
        #expect(LocalState.load(from: home) == LocalState(textSize: .small))
    }

    /// local.json broken by hand while Paneler runs: the folder in use is
    /// written back rather than lost.
    @Test func anUnreadableFileKeepsTheSyncFolder() throws {
        let (a, home) = agent()
        let synced = tempHome()
        _ = call(a, "sync.folder.set", ["path": .string(synced.path)])
        try Data("{,".utf8).write(to: home.appendingPathComponent("local.json"))
        _ = call(a, "text-size.set", ["size": .string("large")])
        #expect(LocalState.load(from: home) == LocalState(settingsFolder: synced.path, textSize: .large))
    }

    /// A size from a newer Paneler, or a value that isn't a word, draws at the
    /// default and never costs this Mac its settings folder.
    @Test func aStoredValueItCannotReadIsTheDefault() throws {
        for value in ["\"enormous\"", "42"] {
            let home = tempHome()
            try Data("{\"settingsFolder\": \"/tmp/sync\", \"textSize\": \(value)}".utf8).write(to: home.appendingPathComponent("local.json"))
            let state = LocalState.load(from: home)
            #expect(state.size == .standard)
            #expect(state.settingsFolder == "/tmp/sync")
        }
    }
}
