import Foundation
import Testing
@testable import PanelerCore

struct ChangelogTests {
    /// The shape scripts/gen-changelog.py writes.
    private let json = #"""
    {
     "repository": "wkoutre/paneler",
     "releases": [
      {"version": "0.1.22", "date": "2026-12-10", "changes": [
        {"text": "Keyboard hints label a browser's page the first time", "pr": 28},
        {"text": "A change with no pull request", "pr": null}]},
      {"version": "0.1.21", "date": "2026-12-10", "changes": [{"text": "Snapped windows can glide into place", "pr": 27}]},
      {"version": "0.1.10", "date": "2026-12-08", "changes": []},
      {"version": "0.1.9", "date": "2026-12-08", "changes": [{"text": "Name your displays", "pr": 9}]}
     ],
     "unreleased": [{"text": "Not yet", "pr": 30}]
    }
    """#

    private func log() throws -> Changelog {
        try JSONDecoder().decode(Changelog.self, from: Data(json.utf8))
    }

    /// A host with this changelog built in.
    private struct LogHost: AgentHost {
        var log: Changelog?
        var version: String { "0.1.22" }
        var changelog: Changelog? { log }
        func shortcutProblems() -> [String: String] { [:] }
        func preview(_ placement: Placement) throws {}
        func configChanged() {}
        func openAtLogin(_ set: Bool?) throws -> Bool { false }
        func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
    }

    private func agent(_ log: Changelog?) -> Agent {
        Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]), host: LogHost(log: log))
    }

    @Test func readsWhatTheGeneratorWrites() throws {
        let log = try log()
        #expect(log.releases.map(\.version) == ["0.1.22", "0.1.21", "0.1.10", "0.1.9"])
        #expect(log.releases[0].changes[1] == Changelog.Change(text: "A change with no pull request", pr: nil))
        #expect(log.unreleased == [Changelog.Change(text: "Not yet", pr: 30)])
        let bare = try JSONDecoder().decode(Changelog.self, from: Data(#"{"repository":null,"releases":[]}"#.utf8))
        #expect(bare.releases.isEmpty && bare.unreleased == nil)
    }

    @Test func linksAChangeToItsPullRequest() throws {
        let log = try log()
        #expect(log.link(for: log.releases[0].changes[0])?.absoluteString == "https://github.com/wkoutre/paneler/pull/28")
        #expect(log.link(for: log.releases[0].changes[1]) == nil)
        #expect(Changelog(repository: nil, releases: log.releases).link(for: log.releases[0].changes[0]) == nil)
    }

    @Test func sinceAndLimitCompareVersionsAsNumbers() throws {
        let log = try log()
        // 0.1.10 is newer than 0.1.9, though "10" sorts before "9" as text.
        #expect(log.releases(since: "0.1.9").map(\.version) == ["0.1.22", "0.1.21", "0.1.10"])
        #expect(log.releases(since: "0.1.21").map(\.version) == ["0.1.22"])
        #expect(log.releases(since: "0.1.22").isEmpty)
        #expect(log.releases(limit: 2).map(\.version) == ["0.1.22", "0.1.21"])
        #expect(log.releases(since: "0.1.9", limit: 1).map(\.version) == ["0.1.22"])
    }

    @Test func parsesOnlyThreeWholeNumbers() {
        #expect(Changelog.parts("0.1.22") == [0, 1, 22])
        #expect(Changelog.parts("0.1") == nil)
        #expect(Changelog.parts("0.1.x") == nil)
        #expect(Changelog.parts("0.1.-1") == nil)
        #expect(Changelog.parts("") == nil)
    }

    @Test func aReleaseDateIsADay() throws {
        let day = try #require(try log().releases[0].day)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let c = utc.dateComponents([.year, .month, .day], from: day)
        #expect(c.year == 2026 && c.month == 12 && c.day == 10)
        #expect(Changelog.Release(version: "1.0.0", date: "soon", changes: []).day == nil)
    }

    @Test func loadsFromAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("changelog-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(Changelog.load(from: url)?.releases.count == 4)
        #expect(Changelog.load(from: url.appendingPathExtension("missing")) == nil)
    }

    // MARK: paneler changelog list

    @Test func theCommandListsReleasesWithLinks() throws {
        let out = call(agent(try log()), "changelog.list", ["limit": .number(1)])
        #expect(out["ok"] as? Bool == true)
        let data = try #require(out["data"] as? [String: Any])
        #expect(data["installed"] as? String == "0.1.22")
        let releases = try #require(data["releases"] as? [[String: Any]])
        #expect(releases.map { $0["version"] as? String } == ["0.1.22"])
        let changes = try #require(releases[0]["changes"] as? [[String: Any]])
        #expect(changes[0]["pr"] as? Int == 28)
        #expect(changes[0]["link"] as? String == "https://github.com/wkoutre/paneler/pull/28")
        #expect(changes[1].keys.sorted() == ["text"])
        #expect(data["note"] == nil)
    }

    @Test func theCommandRefusesBadInput() throws {
        let a = agent(try log())
        for input: [String: JSONValue] in [["since": .string("soon")], ["since": .string("0.1")], ["limit": .number(0)], ["limit": .number(1.5)], ["limit": .bool(true)]] {
            let out = call(a, "changelog.list", input)
            #expect(out["ok"] as? Bool == false, "accepted \(input)")
            #expect((out["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        }
        let since = call(a, "changelog.list", ["since": .string("0.1.21")])["data"] as? [String: Any]
        #expect((since?["releases"] as? [Any])?.count == 1)
    }

    @Test func aBuildWithoutHistorySaysSo() throws {
        let data = try #require(call(agent(nil), "changelog.list")["data"] as? [String: Any])
        #expect((data["releases"] as? [Any])?.isEmpty == true)
        #expect(data["note"] is String)
    }

    @Test func isACommandTheCLICanReach() {
        #expect(Agent.commands.contains("changelog.list"))
    }
}
