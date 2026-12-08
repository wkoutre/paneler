import Foundation
import Testing
@testable import PanelerCore

/// A Mac that ran Perch keeps its settings, its file and its command after the
/// rename to Paneler.
@Suite struct FormerNameTests {
    func tempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("paneler-former-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func movesTheLocalFolderAndRenamesTheConfig() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = base.appendingPathComponent("Perch")
        try write("{\"positions\":[]}", to: old.appendingPathComponent("perch.json"))
        try write("x", to: old.appendingPathComponent("perch.sock"))

        let done = FormerName.migrate(applicationSupport: base)

        let new = base.appendingPathComponent("Paneler")
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: new.appendingPathComponent("paneler.json").path))
        #expect(!FileManager.default.fileExists(atPath: new.appendingPathComponent("perch.json").path))
        #expect(!FileManager.default.fileExists(atPath: new.appendingPathComponent("perch.sock").path))
        #expect(done.count == 2)
    }

    @Test func renamesTheConfigInASyncFolder() throws {
        let base = try tempFolder()
        let sync = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base); try? FileManager.default.removeItem(at: sync) }
        let old = base.appendingPathComponent("Perch")
        try LocalState(settingsFolder: sync.path).save(to: old)
        try write("{}", to: sync.appendingPathComponent("perch.json"))

        FormerName.migrate(applicationSupport: base)

        let locations = Locations(local: base.appendingPathComponent("Paneler"), settings: sync)
        #expect(LocalState.load(from: locations.local).settingsFolder == sync.path)
        #expect(FileManager.default.fileExists(atPath: locations.configFile.path))
        #expect(!FileManager.default.fileExists(atPath: sync.appendingPathComponent("perch.json").path))
    }

    @Test func pointsASettingsFolderThatWasTheOldLocalFolderAtTheNewOne() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = base.appendingPathComponent("Perch")
        try LocalState(settingsFolder: old.path).save(to: old)
        try write("{}", to: old.appendingPathComponent("perch.json"))

        FormerName.migrate(applicationSupport: base)

        let new = base.appendingPathComponent("Paneler")
        #expect(LocalState.load(from: new).settingsFolder == new.path)
        #expect(FileManager.default.fileExists(atPath: new.appendingPathComponent("paneler.json").path))
    }

    @Test func neverOverwritesWhatPanelerAlreadyHas() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("old", to: base.appendingPathComponent("Perch/perch.json"))
        try write("new", to: base.appendingPathComponent("Paneler/paneler.json"))

        #expect(FormerName.migrate(applicationSupport: base).isEmpty)
        #expect(FileManager.default.fileExists(atPath: base.appendingPathComponent("Perch/perch.json").path))
        let kept = try String(contentsOf: base.appendingPathComponent("Paneler/paneler.json"), encoding: .utf8)
        #expect(kept == "new")
    }

    @Test func doesNothingOnAMacThatNeverRanPerch() throws {
        let base = try tempFolder()
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(FormerName.migrate(applicationSupport: base).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: base.appendingPathComponent("Paneler").path))
    }

    @Test func replacesThePerchCommandLink() throws {
        let bin = try tempFolder()
        defer { try? FileManager.default.removeItem(at: bin) }
        let helper = URL(fileURLWithPath: "/Applications/Paneler.app/Contents/Helpers/paneler")
        try FileManager.default.createSymbolicLink(
            at: bin.appendingPathComponent("perch"),
            withDestinationURL: URL(fileURLWithPath: "/Applications/Perch.app/Contents/Helpers/perch"))

        #expect(FormerName.migrateCommand(bin: bin, helper: helper))

        #expect((try? FileManager.default.attributesOfItem(atPath: bin.appendingPathComponent("perch").path)) == nil)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: bin.appendingPathComponent("paneler").path) == helper.path)
    }

    @Test func leavesAnotherProgramCalledPerchAlone() throws {
        let bin = try tempFolder()
        defer { try? FileManager.default.removeItem(at: bin) }
        try FileManager.default.createSymbolicLink(
            at: bin.appendingPathComponent("perch"),
            withDestinationURL: URL(fileURLWithPath: "/opt/homebrew/bin/something-else"))

        #expect(!FormerName.migrateCommand(bin: bin, helper: URL(fileURLWithPath: "/x/Paneler.app/Contents/Helpers/paneler")))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: bin.appendingPathComponent("perch").path) == "/opt/homebrew/bin/something-else")
        #expect((try? FileManager.default.attributesOfItem(atPath: bin.appendingPathComponent("paneler").path)) == nil)
    }
}
