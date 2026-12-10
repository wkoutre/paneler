import Foundation
import Testing
@testable import PanelerCore

@Suite struct GeometryTests {
    @Test func cocoaToTopLeft() {
        // A display above the main one: Cocoa y = 982 (main's top), height 1440.
        let cocoa = Rect(x: 0, y: 982, w: 2560, h: 1440)
        #expect(Coordinates.topLeft(fromCocoa: cocoa, mainHeight: 982) == Rect(x: 0, y: -1440, w: 2560, h: 1440))
        #expect(Coordinates.cocoa(fromTopLeft: Rect(x: 0, y: -1440, w: 2560, h: 1440), mainHeight: 982) == cocoa)
        // The main display maps onto itself.
        #expect(Coordinates.topLeft(fromCocoa: Rect(x: 0, y: 0, w: 1512, h: 982), mainHeight: 982) == Rect(x: 0, y: 0, w: 1512, h: 982))
    }

    @Test func displayForWindowUsesMostOverlap() {
        let ds = [Fixture.laptop, Fixture.studio]
        // Mostly on the studio display, a little on the laptop.
        #expect(displayFor(window: Rect(x: -700, y: 100, w: 800, h: 600), in: ds)?.id == 2)
        #expect(displayFor(window: Rect(x: -100, y: 100, w: 800, h: 600), in: ds)?.id == 1)
        // Off every display: the nearest.
        #expect(displayFor(window: Rect(x: 4000, y: 100, w: 100, h: 100), in: ds)?.id == 1)
        #expect(displayFor(window: Rect(x: 0, y: 0, w: 1, h: 1), in: []) == nil)
    }

    @Test func intersectionAndCloseness() {
        let a = Rect(x: 0, y: 0, w: 100, h: 100)
        #expect(a.intersection(Rect(x: 50, y: 50, w: 100, h: 100)) == Rect(x: 50, y: 50, w: 50, h: 50))
        #expect(a.intersection(Rect(x: 100, y: 0, w: 10, h: 10)) == nil)
        #expect(a.isClose(to: Rect(x: 1, y: 2, w: 99, h: 101)))
        #expect(!a.isClose(to: Rect(x: 3, y: 0, w: 100, h: 100)))
    }
}

@Suite struct ShortcutTests {
    @Test func everySystemShortcutParses() {
        for text in Shortcut.systemShortcutList.keys { #expect((try? Shortcut(text)) != nil, "\(text)") }
        #expect(Shortcut.systemShortcuts.count == Shortcut.systemShortcutList.count)
    }

    @Test func parsesAndNormalizes() throws {
        #expect(try Shortcut("cmd+opt+ctrl+1").description == "ctrl+opt+cmd+1")
        #expect(try Shortcut("⌃+⌥+⌘+left").description == "ctrl+opt+cmd+left")
        #expect(try Shortcut("Control + Option + K").description == "ctrl+opt+k")
        #expect(try Shortcut("cmd+shift+←").key == "left")
        #expect(try Shortcut("f13").description == "f13")
        #expect(try Shortcut("ctrl+opt+cmd+1").symbols == "⌃⌥⌘1")
        #expect(try Shortcut("ctrl+opt+cmd+1").keyCode == 0x12)
        #expect(try Shortcut("ctrl+opt+cmd+1").carbonFlags == 0x1000 | 0x0800 | 0x0100)
    }

    @Test func refusesWhatMacOSWontDeliverOrWouldHurt() {
        for bad in ["k", "1", "opt+k", "shift+k", "opt+shift+k", "ctrl+opt", "fn+ctrl+left", "cmd+k+j", "ctrl+banana", "", "cmd+"] {
            #expect(throws: PanelerError.self, "\(bad)") { try Shortcut(bad) }
        }
    }

    @Test func sameShortcutsCompareEqual() throws {
        #expect(try Shortcut("cmd+ctrl+1") == Shortcut("ctrl+cmd+1"))
    }
}

@Suite struct DisplayMatcherTests {
    @Test func matchesByUUIDAndBuiltin() {
        let map = DisplayMatcher.assign(Fixture.config().displays, to: [Fixture.laptop, Fixture.studio])
        #expect(map == [1: "laptop", 2: "studio"])
    }

    @Test func sameMonitorOnAnotherMacMatchesBySerial() {
        // Another Mac gives the studio display another UUID; the serial still says it's the same monitor.
        var other = Fixture.studio
        other.uuid = "ZZZZ-OTHER-MAC"
        other.id = 9
        let map = DisplayMatcher.assign(Fixture.config().displays, to: [other])
        #expect(map == [9: "studio"])
    }

    @Test func differentSerialIsADifferentMonitor() {
        var other = Fixture.studio
        other.uuid = "ZZZZ"
        other.serial = 888
        #expect(DisplayMatcher.assign(Fixture.config().displays, to: [other]).isEmpty)
    }

    @Test func identicalTwinsAreToldApartByOrder() {
        let all = [Fixture.laptop, Fixture.twinA, Fixture.twinB]
        let left = DisplayMatcher.fingerprint(of: Fixture.twinA, among: all)
        let right = DisplayMatcher.fingerprint(of: Fixture.twinB, among: all)
        #expect(left.order == 0 && right.order == 1)
        // On another Mac: other UUIDs, and macOS lists them in the other order.
        var a = Fixture.twinA, b = Fixture.twinB
        a.uuid = "X1"; b.uuid = "X2"
        a.id = 30; b.id = 40
        let entries = [
            "left": DisplayEntry(match: DisplayMatch(vendor: 7789, model: 100, order: 0)),
            "right": DisplayEntry(match: DisplayMatch(vendor: 7789, model: 100, order: 1)),
        ]
        let map = DisplayMatcher.assign(entries, to: [b, a])
        #expect(map == [30: "left", 40: "right"])
    }

    @Test func emptyMatchNeverMatchesAndEachDisplayOnce() {
        let entries = [
            "nothing": DisplayEntry(match: DisplayMatch()),
            "laptop": DisplayEntry(match: DisplayMatch(builtin: true)),
            "laptop-again": DisplayEntry(match: DisplayMatch(builtin: true)),
        ]
        let map = DisplayMatcher.assign(entries, to: [Fixture.laptop])
        #expect(map.count == 1)
        #expect(map[1] == "laptop")
    }

    @Test func builtinFingerprint() {
        #expect(DisplayMatcher.fingerprint(of: Fixture.laptop, among: [Fixture.laptop]) == DisplayMatch(uuid: "AAAA-LAPTOP", builtin: true))
    }
}

@Suite struct FrameTests {
    let area = Rect(x: 100, y: 50, w: 1000, h: 800)

    @Test func anchors() {
        func at(_ a: Anchor) -> Rect { FrameSpec(display: "d", x: 10, y: 20, w: 300, h: 200, anchor: a).absolute(in: area) }
        #expect(at(.topLeft) == Rect(x: 110, y: 70, w: 300, h: 200))
        #expect(at(.topRight) == Rect(x: 790, y: 70, w: 300, h: 200))
        #expect(at(.bottomLeft) == Rect(x: 110, y: 630, w: 300, h: 200))
        #expect(at(.bottomRight) == Rect(x: 790, y: 630, w: 300, h: 200))
        #expect(at(.center) == Rect(x: 460, y: 370, w: 300, h: 200))
    }
}

@Suite struct ResolverTests {
    let config = Fixture.config()
    let displays = [Fixture.laptop, Fixture.studio]

    func window(at r: Rect) -> WindowInfo { WindowInfo(id: 1, app: "Code", frame: r) }

    @Test func usesTheWindowsDisplay() throws {
        let code = config.position("code")!
        let onStudio = try PositionResolver.resolve(position: code, config: config, window: window(at: Rect(x: -2000, y: 0, w: 500, h: 500)), displays: displays)
        #expect(onStudio.display == "studio")
        #expect(onStudio.target == Rect(x: -2560, y: -458, w: 1700, h: 1440))
        #expect(onStudio.targetOnDisplay == Rect(x: 0, y: 0, w: 1700, h: 1440))

        let onLaptop = try PositionResolver.resolve(position: code, config: config, window: window(at: Rect(x: 10, y: 10, w: 500, h: 500)), displays: displays)
        #expect(onLaptop.display == "laptop")
        // Measured from the visible area (below the menu bar).
        #expect(onLaptop.target == Rect(x: 0, y: 38, w: 1200, h: 900))
    }

    @Test func anchoredToTheRightEdge() throws {
        let p = try PositionResolver.resolve(position: config.position("chat")!, config: config,
                                         window: window(at: Rect(x: -2000, y: 0, w: 500, h: 500)), displays: displays)
        #expect(p.target == Rect(x: -860, y: -458, w: 860, h: 1440))
    }

    @Test func resolutionSpecificFrameWins() throws {
        var position = config.position("code")!
        position.frames.append(FrameSpec(display: "studio", size: "2560x1440", x: 5, y: 5, w: 100, h: 100))
        position.frames.append(FrameSpec(display: "studio", size: "3008x1692", x: 9, y: 9, w: 100, h: 100))
        let p = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: -2000, y: 0, w: 1, h: 1)), displays: displays)
        #expect(p.frameIndex == 2)
        // At a resolution with no specific frame, the any-resolution frame applies.
        var bigger = Fixture.studio
        bigger.frame = Rect(x: -3200, y: -818, w: 3200, h: 1800)
        let q = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: -2000, y: 0, w: 1, h: 1)),
                                         displays: [Fixture.laptop, bigger])
        #expect(q.frameIndex == 0)
    }

    @Test func pressingAgainCycles() throws {
        var position = config.position("code")!
        position.frames = [
            FrameSpec(display: "laptop", x: 0, y: 0, w: 756, h: 982),
            FrameSpec(display: "laptop", x: 756, y: 0, w: 756, h: 982),
        ]
        let first = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: displays)
        #expect(first.frameIndex == 0)
        let second = try PositionResolver.resolve(position: position, config: config, window: window(at: first.target), displays: displays)
        #expect(second.frameIndex == 1)
        let third = try PositionResolver.resolve(position: position, config: config, window: window(at: second.target), displays: displays)
        #expect(third.frameIndex == 0)
    }

    @Test func pinnedDisplay() throws {
        var position = config.position("code")!
        position.display = "studio"
        let p = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: displays)
        #expect(p.display == "studio")
        #expect(throws: PanelerError.self) {
            try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: [Fixture.laptop])
        }
    }

    @Test func noFrameSaysSo() {
        let chat = config.position("chat")!
        do {
            _ = try PositionResolver.resolve(position: chat, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: displays)
            Issue.record("expected an error")
        } catch let e as PanelerError {
            #expect(e.code == .noFrameForDisplay)
            #expect(e.hint?.contains("paneler positions capture chat") == true)
        } catch { Issue.record("\(error)") }
    }

    @Test func unnamedDisplay() {
        do {
            _ = try PositionResolver.resolve(position: config.position("code")!, config: config,
                                         window: window(at: Rect(x: 2000, y: 10, w: 5, h: 5)), displays: [Fixture.laptop, Fixture.twinA])
            Issue.record("expected an error")
        } catch let e as PanelerError {
            #expect(e.code == .noFrameForDisplay)
            #expect(e.hint?.contains("paneler displays name 3") == true)
        } catch { Issue.record("\(error)") }
    }

    @Test func scaleFallback() throws {
        var position = config.position("chat")!
        position.fallback = .scale
        // studio 2560x1440 → laptop 1512x982, anchored top-right.
        let p = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: displays)
        #expect(p.scaledFrom == "studio")
        #expect(p.frameIndex == nil)
        let w = (860 * 1512 / 2560.0).rounded()
        #expect(p.target == Rect(x: 1512 - w, y: 0, w: w, h: 982))
        // Works while the source display is disconnected, from its lastSize.
        let q = try PositionResolver.resolve(position: position, config: config, window: window(at: Rect(x: 10, y: 10, w: 5, h: 5)), displays: [Fixture.laptop])
        #expect(q.target == p.target)
    }
}

@Suite struct ValidationTests {
    @Test func fixtureIsValid() {
        #expect(Validation.check(Fixture.config()).filter { $0.severity == .error }.isEmpty)
    }

    @Test func warnsAboutMacOSShortcutsHoweverTheyAreWritten() {
        for text in ["cmd+shift+4", "shift+cmd+4", "command+shift+4"] {
            var c = Fixture.config()
            c.positions[0].shortcut = text
            let warnings = Validation.check(c).filter { $0.severity == .warning }.map(\.message)
            #expect(warnings.contains { $0.contains("Screenshot") }, "\(text): \(warnings)")
        }
    }

    @Test func findsProblems() {
        var c = Fixture.config()
        c.positions.append(Position(id: "code", name: "Again", shortcut: "cmd+opt+ctrl+1", frames: [
            FrameSpec(display: "moon", size: "big", x: 0, y: 0, w: 0, h: 10),
        ]))
        c.positions.append(Position(id: "Bad Id", name: " ", shortcut: "opt+k", display: "nowhere"))
        c.displays["bad key"] = DisplayEntry(match: DisplayMatch(vendor: 1))
        let messages = Validation.check(c).filter { $0.severity == .error }.map(\.description)
        let all = messages.joined(separator: "\n")
        #expect(all.contains("Two positions have the id \"code\""))
        #expect(all.contains("already the shortcut for code"))
        #expect(all.contains("No display is named \"moon\""))
        #expect(all.contains("\"big\" isn't a size"))
        #expect(all.contains("Width must be more than 0"))
        #expect(all.contains("positions[Bad Id].id"))
        #expect(all.contains("A position needs a name"))
        #expect(all.contains("only opt and shift"))
        #expect(all.contains("No display is named \"nowhere\""))
        #expect(all.contains("displays.bad key"))
        #expect(all.contains("vendor and model go together"))
    }

    @Test func newerFileIsRefused() {
        var c = Fixture.config()
        c.version = 2
        #expect(throws: PanelerError.self) { try Validation.require(c) }
    }

    @Test func warnsAboutMacOSShortcuts() {
        var c = Fixture.config()
        c.positions[0].shortcut = "ctrl+left"
        let w = Validation.check(c).filter { $0.severity == .warning }
        #expect(w.contains { $0.message.contains("Mission Control") })
    }

    @Test func slugs() {
        #expect(Validation.slug(from: "Code editor") == "code-editor")
        #expect(Validation.slug(from: "  Zoom / Meet!! ") == "zoom-meet")
        #expect(Validation.slug(from: "Café") == "cafe")
        #expect(Validation.slug(from: "!!!") == "position")
        #expect(Validation.isSlug("studio-2"))
        #expect(!Validation.isSlug("-x"))
        #expect(!Validation.isSlug("Studio"))
    }
}

@Suite struct StoreTests {
    @Test func readsPaneler01FilesThatCalledPositionsSpots() throws {
        let home = tempHome()
        let store = ConfigStore(folder: home)
        let old = #"{"version":1,"displays":{},"spots":[{"id":"left","name":"Left","frames":[]}]}"#
        try Data(old.utf8).write(to: store.file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: store.file.path)
        let loaded = try store.load()
        #expect(loaded.positions.map(\.id) == ["left"])
        try store.save(loaded)
        let text = try String(contentsOf: store.file, encoding: .utf8)
        #expect(text.contains("\"positions\"") && !text.contains("\"spots\""))
    }

    @Test func roundTripsAtomicallyAndPrivately() throws {
        let home = tempHome()
        let store = ConfigStore(folder: home)
        #expect(try store.load() == PanelerConfig())
        try store.save(Fixture.config())
        var loaded = try store.load()
        loaded.schema = nil
        var expected = Fixture.config()
        expected.schema = nil
        #expect(loaded == expected)
        let perms = try FileManager.default.attributesOfItem(atPath: store.file.path)[.posixPermissions] as! NSNumber
        #expect(perms.intValue & 0o777 == 0o600)
        // No temp files left behind.
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path) == ["paneler.json"])
        let text = try String(contentsOf: store.file, encoding: .utf8)
        #expect(text.hasPrefix("{\n  \"$schema\""))
    }

    @Test func refusesAFileOthersCanWrite() throws {
        let store = ConfigStore(folder: tempHome())
        try store.save(Fixture.config())
        try FileManager.default.setAttributes([.posixPermissions: 0o666], ofItemAtPath: store.file.path)
        #expect(throws: PanelerError.self) { try store.load() }
    }

    @Test func refusesToSaveInvalidConfig() throws {
        let store = ConfigStore(folder: tempHome())
        var c = Fixture.config()
        c.positions[0].frames[0].w = -1
        #expect(throws: PanelerError.self) { try store.save(c) }
        #expect(!FileManager.default.fileExists(atPath: store.file.path))
    }

    @Test func explainsBadJSON() throws {
        do {
            _ = try ConfigStore.decode(Data(#"{"positions": [{"name": "x"}]}"#.utf8))
            Issue.record("expected an error")
        } catch let e as PanelerError {
            #expect(e.code == .badConfig)
            #expect(e.message.contains("\"id\""))
        }
        // Missing optional parts are fine.
        #expect(try ConfigStore.decode(Data(#"{"positions": [{"id": "x"}]}"#.utf8)).positions[0].name == "x")
    }

    @Test func positionsConflictCopies() {
        for yes in ["paneler (1).json", "paneler 2.json", "paneler (Nick's conflicted copy 2026-12-06).json", "paneler-2.json", "paneler_conflict.json"] {
            #expect(ConfigStore.isConflictCopy(yes), "\(yes)")
        }
        for no in ["paneler.json", "panelerance.json", "paneler.json.bak", "local.json", "paneler-old.json"] {
            #expect(!ConfigStore.isConflictCopy(no), "\(no)")
        }
    }

    @Test func locations() {
        let l = Locations.resolve(environment: ["PANELER_HOME": "/tmp/x"])
        #expect(l.local.path == "/tmp/x")
        #expect(l.configFile.path == "/tmp/x/paneler.json")
        #expect(l.socket.path == "/tmp/x/paneler.sock")
    }
}

@Suite struct RecorderTests {
    @Test func fromKeyPress() throws {
        #expect(try Shortcut(keyCode: 0x12, modifiers: [.control, .option, .command]).description == "ctrl+opt+cmd+1")
        #expect(try Shortcut(keyCode: 0x7B, modifiers: [.command, .shift]).description == "shift+cmd+left")
        #expect(throws: PanelerError.self) { try Shortcut(keyCode: 0x28, modifiers: [.option]) }
        #expect(throws: PanelerError.self) { try Shortcut(keyCode: 0xFF, modifiers: [.command]) }
    }
}

/// schema/paneler.schema.json describes the file Paneler writes: every key Paneler
/// writes is in the schema (which refuses unknown keys), so an editor that
/// validates against it never flags a file Paneler made.
@Suite struct SchemaTests {
    static let schemaURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("schema/paneler.schema.json")

    func properties(_ node: Any?) -> Set<String> {
        Set(((node as? [String: Any])?["properties"] as? [String: Any])?.keys ?? [:].keys)
    }

    @Test func everyWrittenKeyIsInTheSchema() throws {
        let schema = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.schemaURL)) as! [String: Any]
        let defs = schema["$defs"] as! [String: Any]
        var config = Fixture.config()
        config.displays["studio"]?.title = "Studio"
        config.displays["studio"]?.lastSize = "2560x1440"
        config.positions[0].display = "studio"
        config.positions[0].fallback = .scale
        config.positions[0].frames[0].size = "2560x1440"
        config.positions[0].frames[0].area = .visible
        config.positions[0].frames[0].anchor = .center
        config.layouts = [Layout(id: "desk", name: "Desk", shortcut: "ctrl+opt+cmd+1", auto: true, screens: ["studio"],
                                 windows: [LayoutWindow(app: "com.apple.Safari", appName: "Safari", title: "Home", display: "studio",
                                                        x: 0, y: 0, w: 100, h: 100, size: "2560x1440", desktop: 2)])]
        config.shortcuts = [Action.nextDisplay.rawValue: "ctrl+opt+cmd+right"]
        config.positions[0].dropZone = true
        config.zones = ZoneSettings(enabled: false, edges: ["bottom": "bottom-half"], reveal: .option)
        config.animation = AnimationSettings(enabled: true, duration: 300, easing: .snappy)
        let written = try JSONSerialization.jsonObject(with: Files.encoder.encode(config)) as! [String: Any]

        #expect(Set(written.keys).isSubset(of: properties(schema)))
        for display in (written["displays"] as! [String: Any]).values {
            let d = display as! [String: Any]
            #expect(Set(d.keys).isSubset(of: properties(defs["display"])))
            let match = properties((defs["display"] as! [String: Any])["properties"].flatMap { ($0 as! [String: Any])["match"] })
            #expect(Set((d["match"] as! [String: Any]).keys).isSubset(of: match))
        }
        for position in written["positions"] as! [[String: Any]] {
            #expect(Set(position.keys).isSubset(of: properties(defs["position"])))
            for frame in position["frames"] as! [[String: Any]] {
                #expect(Set(frame.keys).isSubset(of: properties(defs["frame"])))
            }
        }
        for layout in written["layouts"] as! [[String: Any]] {
            #expect(Set(layout.keys).isSubset(of: properties(defs["layout"])))
            for window in layout["windows"] as! [[String: Any]] {
                #expect(Set(window.keys).isSubset(of: properties(defs["layoutWindow"])))
            }
        }
        let names = ((schema["properties"] as! [String: Any])["shortcuts"] as! [String: Any])["propertyNames"] as! [String: Any]
        #expect(Set(names["enum"] as! [String]) == Set(Action.allCases.map(\.rawValue)))
        #expect(written["shortcuts"] != nil)
        let zones = (schema["properties"] as! [String: Any])["zones"] as! [String: Any]
        #expect(Set((written["zones"] as! [String: Any]).keys).isSubset(of: properties(zones)))
        let zoneProps = zones["properties"] as! [String: Any]
        let edgeNames = ((zoneProps["edges"] as! [String: Any])["propertyNames"] as! [String: Any])["enum"] as! [String]
        #expect(Set(edgeNames) == Set(ScreenEdge.allCases.map(\.rawValue)))
        #expect(Set((zoneProps["reveal"] as! [String: Any])["enum"] as! [String]) == Set(ZoneReveal.allCases.map(\.rawValue)))
        let animation = (schema["properties"] as! [String: Any])["animation"] as! [String: Any]
        #expect(Set((written["animation"] as! [String: Any]).keys) == properties(animation))
        let easings = ((animation["properties"] as! [String: Any])["easing"] as! [String: Any])["enum"] as! [String]
        #expect(Set(easings) == Set(Easing.allCases.map(\.rawValue)))
        #expect(written["$schema"] as? String == schema["$id"] as? String)
    }
}
