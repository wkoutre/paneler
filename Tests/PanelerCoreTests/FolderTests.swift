import Foundation
import Testing
@testable import PanelerCore

/// Folder jumping: which folder a Finder window shows, and `paneler folders`.
@Suite struct FolderTests {
    /// Finder's names without the disk, so the cases read the same anywhere.
    func name(_ path: String) -> String { path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent }

    func folder(_ title: String, bar: [String]? = nil, items: [String] = [], columns: Bool = false) -> String? {
        FinderWindow(id: 1, title: title, pathBar: bar.map { $0.map { FinderWindow.Place(name($0), $0) } }, items: items, columns: columns).folder(name: name)
    }

    // MARK: Finder windows. The cases are what Finder showed on macOS 27.2.1.

    @Test func pathBarNamesTheFolder() {
        #expect(folder("Inner", bar: ["/", "/Outer", "/Outer/Inner"]) == "/Outer/Inner")
        #expect(folder("Macintosh HD", bar: ["/"]) == "/")
        // The bar's own names count: iCloud Drive's folder is called something else.
        let cloud = FinderWindow(id: 1, title: "iCloud Drive", pathBar: [.init("iCloud Drive", "/n/com~apple~CloudDocs/")])
        #expect(cloud.folder(name: name) == "/n/com~apple~CloudDocs")
    }

    @Test func aSelectionDoesntChangeTheFolder() {
        let inner = ["/Inner/Deep", "/Inner/two.txt"]
        #expect(folder("Inner", bar: ["/", "/Inner", "/Inner/two.txt"], items: inner) == "/Inner")
        #expect(folder("Inner", bar: ["/", "/Inner", "/Inner/Deep"], items: inner) == "/Inner")
        // Selected inside an open triangle: two steps past the folder.
        #expect(folder("Inner", bar: ["/", "/Inner", "/Inner/Deep", "/Inner/Deep/three.txt"], items: inner + ["/Inner/Deep/three.txt"]) == "/Inner")
        // In columns, selecting a folder shows it, and the title says so.
        #expect(folder("Deep", bar: ["/", "/Inner", "/Inner/Deep"], columns: true) == "/Inner/Deep")
        #expect(folder("Inner", bar: ["/", "/Inner", "/Inner/two.txt"], items: ["/x"] + inner, columns: true) == "/Inner")
    }

    @Test func aFolderInsideOneOfTheSameName() {
        // Showing the outer one, with the inner one selected.
        #expect(folder("Docs", bar: ["/", "/Docs", "/Docs/Docs"], items: ["/Docs/Docs", "/Docs/a"]) == "/Docs")
        // Showing the inner one: nothing is listed from the outer one.
        #expect(folder("Docs", bar: ["/", "/Docs", "/Docs/Docs"], items: ["/Docs/Docs/b"]) == "/Docs/Docs")
        #expect(folder("Docs", bar: ["/", "/Docs", "/Docs/Docs"], columns: true) == "/Docs/Docs")
        // Nothing listed says which one.
        #expect(folder("Docs", bar: ["/", "/Docs", "/Docs/Docs"]) == nil)
        #expect(!FinderWindow(id: 1, title: "Docs", pathBar: [.init("Docs", "/Docs")]).needsItems)
    }

    @Test func aTagNamedLikeAFolderIsRefused() {
        // Nothing selected: the path bar is empty.
        #expect(folder("Work", bar: []) == nil)
        // A tagged file selected, inside a folder called the same.
        #expect(folder("Work", bar: ["/", "/Work", "/Work/sub", "/Work/sub/a"], items: ["/Work/sub/a"]) == nil)
        #expect(folder("Work", bar: ["/", "/Work", "/Work/a"], items: ["/Work/a", "/n/b"]) == nil)
        #expect(folder("Work", items: ["/Work/sub/a"]) == nil)
    }

    @Test func withoutAPathBarTheItemsSayWhere() {
        #expect(folder("Docs", items: ["/n/Docs/a", "/n/Docs/b/"]) == "/n/Docs")
        #expect(folder("Docs", items: ["/n/Docs/Deep", "/n/Docs/Deep/b"]) == "/n/Docs")
        #expect(folder("Docs", items: ["/n/x", "/n/Docs/a"], columns: true) == "/n/Docs")
        #expect(folder("Macintosh HD", items: ["/Users"]) == "/")
    }

    @Test func whatIsNotProvedIsRefused() {
        // A search and Recents have an empty path bar, or the selected item's path.
        #expect(folder("Recents", bar: [], items: ["/n/Recents/a"]) == nil)
        #expect(folder("Searching “This Mac”", bar: ["/", "/n", "/n/a"], items: ["/n/a"]) == nil)
        #expect(folder("Recents", items: ["/n/Docs/a", "/n/b"]) == nil)
        // A tag named like one of the folders its files are in.
        #expect(folder("Red", items: ["/n/Red/a", "/n/b"]) == nil)
        // An empty folder with the path bar off.
        #expect(folder("Empty") == nil)
        // Two folders called the same: a guess could save a file in the wrong one.
        #expect(folder("Docs", items: ["/a/Docs/x", "/b/Docs/y"]) == nil)
    }

    @Test func accentsMatchHoweverTheyAreWritten() {
        #expect(folder("Caf\u{e9}", bar: ["/", "/Cafe\u{301}"]) == "/Cafe\u{301}")
    }

    @Test func paths() {
        #expect(FolderPath.short("/Users/n/Docs/", home: "/Users/n") == "~/Docs")
        #expect(FolderPath.short("/Users/n", home: "/Users/n") == "~")
        #expect(FolderPath.short("/Users/nick/x", home: "/Users/n") == "/Users/nick/x")
        #expect(FolderPath.full("~/Docs", home: "/Users/n") == "/Users/n/Docs")
        #expect(FolderPath.full("~", home: "/Users/n") == "/Users/n")
        #expect(FolderPath.full("/a//b/../c/") == "/a/c")
        #expect(FolderPath.full("/") == "/")
    }

    @Test func recentFoldersAreNewestFirstWithoutRepeats() {
        var r = RecentFolders()
        for i in 1...10 { r.add("/\(i)") }
        r.add("/5")
        #expect(r.folders == ["/5", "/10", "/9", "/8", "/7", "/6", "/4", "/3"])
    }

    @Test func aSlowAnswerIsReadAgainNotTakenForNone() {
        let slow = SlowAnswers()
        var reads = 0
        // Unanswered twice, then answered.
        let found = slow.settled(within: 5) { () -> [Int] in
            reads += 1
            if reads < 3 { slow.add(); return [] }
            return [7]
        }
        #expect(found == [7] && reads == 3)
        // Nothing there, and the app said so: no second read.
        reads = 0
        #expect(slow.settled(within: 5) { reads += 1; return reads } == 1)
        // Answered, but not with what must be there yet.
        #expect(slow.settled(within: 5, { reads += 1; return reads }) { $0 == 4 } == 4)
        // Never answered.
        #expect(slow.settled(within: 0.05) { slow.add() } == nil)
    }

    // MARK: Commands

    static let textEdit = FileDialog(pid: 7, app: "TextEdit", bundleID: "com.apple.TextEdit", kind: .save, frame: Rect(x: 0, y: 0, w: 500, h: 300), front: true)
    static let preview = FileDialog(pid: 8, app: "Preview", bundleID: "com.apple.Preview", kind: .open, frame: Rect(x: 0, y: 0, w: 500, h: 300))

    func error(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }
    func data(_ r: [String: Any]) -> [String: Any] { r["data"] as? [String: Any] ?? [:] }

    @Test func offUntilTurnedOnAndDefaultsStayOutOfTheFile() throws {
        let (a, home) = agent()
        #expect(data(call(a, "folders.status"))["enabled"] as? Bool == false)
        #expect(try a.store.load().folders.watchesClicks == false)
        _ = call(a, "folders.set", ["enabled": .bool(true)])
        #expect(try a.store.load().folders.watchesClicks)
        _ = call(a, "folders.set", ["finderClick": .bool(false)])
        #expect(try a.store.load().folders.watchesClicks == false)
        _ = call(a, "folders.set", ["enabled": .bool(false), "finderClick": .bool(true)])
        #expect(try a.store.load().folders == FolderSettings())
        #expect(error(call(a, "folders.set")) == "BAD_INPUT")
        let text = try String(contentsOf: home.appendingPathComponent("paneler.json"), encoding: .utf8)
        #expect(!text.contains("folders"))
    }

    @Test func favorites() throws {
        let (a, _) = agent()
        let dir = tempHome().path
        #expect(error(call(a, "folders.add", ["path": .string(dir + "/nope")])) == "NO_FOLDER")
        #expect(error(call(a, "folders.add", ["path": .string("relative")])) == "BAD_INPUT")
        _ = call(a, "folders.add", ["path": .string(dir + "/")])
        _ = call(a, "folders.add", ["path": .string(dir)])
        _ = call(a, "folders.add", ["path": .string("~")])
        #expect(try a.store.load().folders.favorites == [dir, "~"])
        let list = data(call(a, "folders.status"))["favorites"] as? [[String: Any]]
        #expect(list?.map { $0["path"] as? String } == [dir, NSHomeDirectory()])
        // A favorite whose folder is gone can still be removed.
        try FileManager.default.removeItem(atPath: dir)
        #expect((data(call(a, "folders.status"))["favorites"] as? [[String: Any]])?[0]["exists"] as? Bool == false)
        _ = call(a, "folders.remove", ["path": .string(dir)])
        #expect(error(call(a, "folders.remove", ["path": .string(dir)])) == "NO_FOLDER")
        #expect(try a.store.load().folders.favorites == ["~"])
    }

    @Test func jumpsToAPathAndRemembersItOnThisMacOnly() throws {
        let system = FakeSystem()
        system.openDialogs = [Self.preview, Self.textEdit]
        let (a, home) = agent(system)
        let dir = tempHome().path
        let r = call(a, "folders.jump", ["path": .string(dir)])
        #expect(r["ok"] as? Bool == true)
        // The app in front, not the first one listed.
        #expect(system.sent.map(\.0) == [7] && system.sent.map(\.1) == [dir])
        #expect((data(call(a, "folders.status"))["recent"] as? [[String: Any]])?.map { $0["path"] as? String } == [dir])
        #expect(try a.store.load().folders.isDefault)
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("recent-folders.json").path))
        #expect(data(call(a, "folders.forget"))["forgotten"] as? Int == 1)
        #expect((data(call(a, "folders.status"))["recent"] as? [Any])?.isEmpty == true)
    }

    @Test func jumpsToAFinderWindowsFolder() throws {
        let system = FakeSystem()
        system.openDialogs = [Self.textEdit]
        let one = tempHome().path, two = tempHome().path
        system.finder = [FinderWindow(id: 1, title: one, pathBar: [.init(one, one)]), FinderWindow(id: 2, title: two, pathBar: [.init(two, two)]),
                         FinderWindow(id: 3, title: "Recents", pathBar: [])]
        let (a, _) = agent(system)
        // Finder's folders are listed whether or not a window waits for one.
        system.openDialogs = []
        #expect((data(call(a, "folders.status"))["finder"] as? [Any])?.count == 2)
        system.openDialogs = [Self.textEdit]
        _ = call(a, "folders.jump")
        _ = call(a, "folders.jump", ["finderWindow": .number(2)])
        #expect(system.sent.map(\.1) == [one, two])
        #expect(error(call(a, "folders.jump", ["finderWindow": .number(3)])) == "NO_FOLDER")
        #expect(error(call(a, "folders.jump", ["finderWindow": .number(9)])) == "NO_WINDOW")
        #expect(error(call(a, "folders.jump", ["finderWindow": .number(-1)])) == "BAD_INPUT")
        #expect(system.sent.count == 2)
        let status = data(call(a, "folders.status"))
        #expect((status["finder"] as? [[String: Any]])?.map { $0["window"] as? Int } == [1, 2])
        #expect((status["notes"] as? [String])?.count == 1)
        #expect((status["dialog"] as? [String: Any])?["app"] as? String == "TextEdit")
    }

    @Test func refusesWithoutTouchingAnything() throws {
        let system = FakeSystem()
        let (a, _) = agent(system)
        let dir = tempHome().path
        #expect(error(call(a, "folders.jump", ["path": .string(dir)])) == "NO_DIALOG")
        // One app with two of them, not in front (Finder is, after a click): its front one.
        var behind = Self.textEdit
        behind.front = false
        system.openDialogs = [behind, behind]
        #expect((data(call(a, "folders.jump", ["path": .string(dir), "dryRun": .bool(true)]))["dialog"] as? [String: Any])?["pid"] as? Int == 7)
        // Two apps, neither in front.
        var other = Self.textEdit
        other.front = false
        system.openDialogs = [other, Self.preview]
        #expect((data(call(a, "folders.status"))["notes"] as? [String])?.count == 1)
        #expect(error(call(a, "folders.jump", ["path": .string(dir)])) == "BAD_INPUT")
        _ = call(a, "folders.jump", ["path": .string(dir), "app": .string("Preview"), "dryRun": .bool(true)])
        #expect(system.sent.isEmpty)
        #expect(error(call(a, "folders.jump", ["path": .string(dir + "/nope"), "app": .string("Preview")])) == "NO_FOLDER")
        // Paneler never drives the apps that guard permissions and passwords.
        system.openDialogs = [FileDialog(pid: 9, app: "Passwords", bundleID: "com.apple.Passwords", kind: .save, frame: Rect(x: 0, y: 0, w: 1, h: 1), front: true)]
        #expect(error(call(a, "folders.jump", ["path": .string(dir)])) == "PROTECTED_APP")
        #expect(system.sent.isEmpty)
        // A jump that failed isn't a recent folder.
        system.openDialogs = [Self.textEdit]
        system.sendError = PanelerError(.dialogFailed, "no")
        #expect(error(call(a, "folders.jump", ["path": .string(dir)])) == "DIALOG_FAILED")
        #expect((data(call(a, "folders.status"))["recent"] as? [Any])?.isEmpty == true)
    }

    @Test func statusWorksWithoutAccessibility() {
        let system = FakeSystem()
        system.trusted = false
        let (a, _) = agent(system)
        let status = data(call(a, "folders.status"))
        #expect((status["notes"] as? [String])?.count == 1)
        #expect(status["dialog"] == nil)
    }
}
