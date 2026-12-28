import Foundation
import Testing
@testable import PanelerCore

/// Leaving a sync folder, and a sync folder that isn't there.
@Suite struct SettingsFolderTests {
    private func ids(_ a: Agent) -> [String] {
        (call(a, "positions.list")["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }

    private func code(_ r: [String: Any]) -> String? { (r["error"] as? [String: Any])?["code"] as? String }

    /// An agent syncing through `<home>/Drive/Paneler`.
    private func syncing() throws -> (agent: Agent, home: URL, drive: URL, folder: URL) {
        let (a, home) = agent()
        let drive = home.appendingPathComponent("Drive", isDirectory: true)
        let folder = drive.appendingPathComponent("Paneler", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(call(a, "sync.folder.set", ["path": .string(folder.path)])["ok"] as? Bool == true)
        return (a, home, drive, folder)
    }

    private func restarted(_ home: URL) -> Agent {
        Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": home.path]))
    }

    // MARK: This Mac Only

    @Test func resetKeepsWhatChangedWhileSyncing() throws {
        let (a, home, _, folder) = try syncing()
        _ = call(a, "positions.add", ["name": .string("Added While Syncing")])
        _ = call(a, "positions.remove", ["position": .string("chat")])
        let before = try a.store.load()
        let shared = try Data(contentsOf: folder.appendingPathComponent("paneler.json"))

        let r = call(a, "sync.folder.reset")["data"] as? [String: Any]
        #expect(r?["copied"] as? Bool == true)
        #expect(r?["adopted"] as? Bool == false)
        #expect(try a.store.load() == before)
        #expect(ids(restarted(home)) == ["code", "added-while-syncing"])
        // The other Macs' file is left as it was.
        #expect(try Data(contentsOf: folder.appendingPathComponent("paneler.json")) == shared)
        // So is what this Mac had before syncing, beside the new file.
        let old = try #require(r?["previous"] as? String)
        #expect(try ConfigStore.decode(Data(contentsOf: URL(fileURLWithPath: old))).positions.map(\.id) == ["code", "chat"])
        #expect(a.store.conflictCopies().isEmpty)
    }

    @Test func resetWithNothingChangedKeepsNoOldCopy() throws {
        let (a, _, _, _) = try syncing()
        let r = call(a, "sync.folder.reset")["data"] as? [String: Any]
        #expect(r?["copied"] as? Bool == true)
        #expect(r?["previous"] == nil)
        #expect(ids(a) == ["code", "chat"])
    }

    /// Leaving sync twice keeps both older files.
    @Test func aSecondResetKeepsTheFirstOldCopy() throws {
        let (a, home, _, folder) = try syncing()
        _ = call(a, "positions.add", ["name": .string("One")])
        _ = call(a, "sync.folder.reset")
        _ = call(a, "sync.folder.set", ["path": .string(folder.path)])
        _ = call(a, "positions.add", ["name": .string("Two")])
        _ = call(a, "sync.folder.reset")
        #expect(ids(a) == ["code", "chat", "one", "two"])
        func kept(_ name: String) throws -> [String] {
            try ConfigStore.decode(Data(contentsOf: home.appendingPathComponent(name))).positions.map(\.id)
        }
        #expect(try kept("paneler-before-reset.json") == ["code", "chat"])
        #expect(try kept("paneler-before-reset-2.json") == ["code", "chat", "one"])
        #expect(a.store.conflictCopies().isEmpty)
    }

    /// A synced file with a mistake in it doesn't keep this Mac from leaving.
    @Test func resetFromAFileWithAMistake() throws {
        let (a, _, _, folder) = try syncing()
        var config = Fixture.config()
        config.positions[1].shortcut = config.positions[0].shortcut
        #expect(throws: PanelerError.self) { try Validation.require(config) }
        let data = try Files.encoder.encode(config)
        try Files.writeAtomically(data, to: folder.appendingPathComponent("paneler.json"))
        #expect(call(a, "sync.folder.reset")["ok"] as? Bool == true)
        #expect(a.locations.settings == a.locations.local)
        #expect(try a.store.load() == config)
    }

    @Test func resetOnAMacThatDoesNotSyncChangesNothing() throws {
        let (a, _) = agent()
        #expect(call(a, "sync.folder.reset")["ok"] as? Bool == true)
        #expect(ids(a) == ["code", "chat"])
    }

    /// A synced file that can't be read stops the reset, and nothing moves.
    @Test func resetFromABrokenFileStaysPut() throws {
        let (a, home, _, folder) = try syncing()
        try Data("{ not json".utf8).write(to: folder.appendingPathComponent("paneler.json"))
        #expect(code(call(a, "sync.folder.reset")) == "BAD_CONFIG")
        #expect(a.locations.settings.path == folder.path)
        #expect(restarted(home).locations.settings.path == folder.path)
    }

    // MARK: The folder isn't there

    @Test func aMissingFolderIsAnErrorEverywhere() throws {
        let (_, home, drive, folder) = try syncing()
        let away = home.appendingPathComponent("Away")
        try FileManager.default.moveItem(at: drive, to: away)
        let a = restarted(home)
        for command in ["status", "positions.list", "shortcuts.check", "config.show"] {
            #expect(code(call(a, command)) == "SETTINGS_MISSING", "\(command)")
        }
        let doctor = call(a, "doctor")["data"] as? [String: Any]
        #expect(doctor?["ok"] as? Bool == false)
        let checks = doctor?["checks"] as? [[String: Any]] ?? []
        #expect(checks.contains { $0["id"] as? String == "config" && $0["status"] as? String == "fail" && ($0["summary"] as? String)?.contains(folder.path) == true })
        let sync = call(a, "sync.status")["data"] as? [String: Any]
        #expect((sync?["problem"] as? String)?.contains(folder.path) == true)
        #expect((call(a, "config.check")["data"] as? [String: Any])?["ok"] as? Bool == false)

        // A change is refused, and nothing is written where the folder was.
        #expect(code(call(a, "zones.set", ["enabled": .bool(true)])) == "SETTINGS_MISSING")
        #expect(code(call(a, "positions.add", ["name": .string("X")])) == "SETTINGS_MISSING")
        #expect(!FileManager.default.fileExists(atPath: drive.path))

        // It works again as soon as the folder is back.
        try FileManager.default.moveItem(at: away, to: drive)
        #expect(ids(a) == ["code", "chat"])
        #expect((call(a, "sync.status")["data"] as? [String: Any])?["problem"] == nil)
    }

    /// The folder is there but its paneler.json isn't (not downloaded yet).
    @Test func aFolderWithoutItsFileIsMissingToo() throws {
        let (a, _, _, folder) = try syncing()
        try FileManager.default.removeItem(at: folder.appendingPathComponent("paneler.json"))
        #expect(code(call(a, "status")) == "SETTINGS_MISSING")
        #expect(code(call(a, "zones.set", ["enabled": .bool(true)])) == "SETTINGS_MISSING")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("paneler.json").path))
    }

    /// A Mac that never chose a folder starts empty, as before.
    @Test func aNewMacStartsEmpty() {
        let (a, _) = agent(config: nil)
        #expect(call(a, "status")["ok"] as? Bool == true)
        #expect(call(a, "positions.add", ["name": .string("X")])["ok"] as? Bool == true)
    }

    @Test func resetWithoutTheFolderGoesBackToThisMacsOwnFile() throws {
        let (a, _, drive, _) = try syncing()
        try FileManager.default.removeItem(at: drive)
        let r = call(a, "sync.folder.reset")["data"] as? [String: Any]
        #expect(r?["copied"] as? Bool == false)
        #expect(r?["adopted"] as? Bool == true)
        #expect(ids(a) == ["code", "chat"])
    }

    @Test func choosingAnotherFolderWhileOneIsMissing() throws {
        let (a, home, drive, folder) = try syncing()
        let elsewhere = tempHome(), empty = tempHome()
        try FileManager.default.copyItem(at: folder.appendingPathComponent("paneler.json"), to: elsewhere.appendingPathComponent("paneler.json"))
        try FileManager.default.removeItem(at: drive)
        // An empty folder would need the settings that are missing.
        #expect(code(call(a, "sync.folder.set", ["path": .string(empty.path)])) == "SETTINGS_MISSING")
        #expect(restarted(home).locations.settings.path == folder.path)
        // The folder at its new place has them.
        #expect(call(a, "sync.folder.set", ["path": .string(elsewhere.path)])["ok"] as? Bool == true)
        #expect(ids(a) == ["code", "chat"])
    }

    @Test func watchesTheNearestFolderThatExists() throws {
        let home = tempHome()
        let folder = home.appendingPathComponent("Drive/Paneler", isDirectory: true)
        #expect(ConfigStore.nearestExisting(folder).path == home.path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(ConfigStore.nearestExisting(folder).path == folder.path)
        #expect(ConfigStore.nearestExisting(URL(fileURLWithPath: "/no-such-\(UUID().uuidString)/a/b")).path == "/")
    }
}

/// A number no display or window could have is an answer or an error, never a crash.
@Suite struct ExtremeNumberTests {
    @Test(arguments: [1e19, -1e19, 1e300, 1e15, 9.3e18])
    func farPointsAreAnswered(_ v: Double) {
        let (a, _) = agent()
        for command in ["zones.hit", "zones.drop"] {
            let r = call(a, command, ["x": .number(v), "y": .number(0)])
            #expect(((r["data"] as? [String: Any])?["why"] as? String)?.hasPrefix("No display is at") == true, "\(command) \(v)")
        }
    }

    @Test(arguments: ["inf", "-inf", "nan", "infinity", "1e999"])
    func numbersThatAreNotFiniteAreRefused(_ text: String) {
        let (a, _) = agent()
        let r = call(a, "zones.hit", ["x": .string(text), "y": .number(0)])
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
    }

    @Test(arguments: [2_147_483_648.0, -2_147_483_649, 1e14])
    func aProcessIDTooLargeIsRefused(_ pid: Double) {
        let (a, _) = agent()
        let r = call(a, "folders.jump", ["path": .string("/tmp"), "pid": .number(pid)])
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
    }

    @Test func numbersReadAsBefore() {
        #expect(fmt(12) == "12")
        #expect(fmt(-0.04) == "-0.0")
        #expect(fmt(12.34) == "12.3")
        #expect(fmt(1e19) == "1e+19")
        #expect(fmt(.infinity) == "inf")
    }
}
