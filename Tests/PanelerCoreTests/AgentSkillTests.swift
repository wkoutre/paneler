import Foundation
import Testing
@testable import PanelerCore

/// A host that carries a skill and counts the changes it hears about.
final class SkillHost: AgentHost, @unchecked Sendable {
    let installer: AgentSkill.Installer?
    var changes = 0
    init(_ installer: AgentSkill.Installer?) { self.installer = installer }
    var version: String { "test" }
    func shortcutProblems() -> [String: String] { [:] }
    func preview(_ placement: Placement) throws {}
    func configChanged() {}
    func openAtLogin(_ set: Bool?) throws -> Bool { false }
    func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
    var agentSkill: AgentSkill.Installer? { installer }
    func agentSkillChanged() { changes += 1 }
}

/// Install Skill's file logic and `paneler agent-skill …`, run in a temporary
/// home folder (never the real ~).
@Suite final class AgentSkillTests {
    let home: URL
    let fm = FileManager.default
    let skill = "---\nname: paneler\ndescription: Use Paneler.\n---\n\n# Paneler, this version\n"
    var installer: AgentSkill.Installer { AgentSkill.Installer(home: home, skill: skill) }

    init() throws {
        home = fm.temporaryDirectory.appendingPathComponent("paneler-skill-\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    func agentNamed(_ id: String) -> AgentSkill.CodingAgent { AgentSkill.agents.first { $0.id == id }! }

    func write(_ text: String, at relative: String) throws {
        let u = home.appendingPathComponent(relative)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }

    func run(_ command: String, _ input: [String: JSONValue] = [:], host: SkillHost? = nil) -> (data: [String: Any]?, error: [String: Any]?) {
        let host = host ?? SkillHost(installer)
        let a = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]), host: host)
        let r = call(a, command, input)
        return (r["data"] as? [String: Any], r["error"] as? [String: Any])
    }

    func states(_ d: [String: Any]?) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (d?["agents"] as? [[String: Any]] ?? []).map { ($0["id"] as! String, $0["state"] as! String) })
    }

    @Test func theRepositorysSkillIsNamedPaneler() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: repo.appendingPathComponent("skills/paneler/SKILL.md"), encoding: .utf8)
        #expect(AgentSkill.frontMatterName(text) == "paneler")
    }

    @Test func agentIdsAreUnique() {
        #expect(Set(AgentSkill.agents.map(\.id)).count == AgentSkill.agents.count)
    }

    @Test func aTestRunNeverWritesTheRealHome() {
        let real = URL(fileURLWithPath: "/Users/n")
        #expect(AgentSkill.home(environment: [:], real: real) == real)
        #expect(AgentSkill.home(environment: ["PANELER_HOME": "/tmp/p"], real: real).path == "/tmp/p/agent-home")
        #expect(AgentSkill.home(environment: ["PANELER_HOME": "/tmp/p", "PANELER_SKILL_HOME": "/tmp/s"], real: real).path == "/tmp/s")
    }

    @Test func installWritesTheSkillWhereTheAgentReadsIt() throws {
        let claude = agentNamed("claude-code")
        #expect(installer.state(claude) == .missing)
        try installer.install(claude)
        #expect(installer.state(claude) == .installed)
        let text = try String(contentsOf: home.appendingPathComponent(".claude/skills/paneler/SKILL.md"), encoding: .utf8)
        #expect(text == skill)
    }

    @Test func anOlderPanelerSkillIsOutdatedAndReplaced() throws {
        try write("---\nname: paneler\n---\nold\n", at: ".cursor/skills/paneler/SKILL.md")
        let cursor = agentNamed("cursor")
        #expect(installer.state(cursor) == .outdated)
        #expect(installer.refreshOutdated() == [cursor])
        #expect(installer.state(cursor) == .installed)
    }

    @Test func anotherSkillNamedPanelerIsLeftAlone() throws {
        try write("---\nname: something-else\n---\nmine\n", at: ".claude/skills/paneler/SKILL.md")
        let claude = agentNamed("claude-code")
        #expect(installer.state(claude) == .other)
        #expect(throws: PanelerError.self) { try self.installer.install(claude) }
        #expect(throws: PanelerError.self) { try self.installer.remove(claude) }
        #expect(installer.refreshOutdated().isEmpty)
        let text = try String(contentsOf: home.appendingPathComponent(".claude/skills/paneler/SKILL.md"), encoding: .utf8)
        #expect(text.contains("mine"))
    }

    @Test func aFolderWithNoSkillFileIsSomeoneElses() throws {
        try fm.createDirectory(at: home.appendingPathComponent(".gemini/skills/paneler"), withIntermediateDirectories: true)
        #expect(installer.state(agentNamed("gemini-cli")) == .other)
    }

    @Test func removeTakesOnlyTheLinkWhenTheSkillIsLinked() throws {
        // npx skills add links some agents' folders to one copy elsewhere.
        try write(skill, at: "shared/paneler/SKILL.md")
        try fm.createDirectory(at: home.appendingPathComponent(".claude/skills"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent(".claude/skills/paneler"),
                                  withDestinationURL: home.appendingPathComponent("shared/paneler"))
        let claude = agentNamed("claude-code")
        #expect(installer.state(claude) == .installed)
        try installer.remove(claude)
        #expect(installer.state(claude) == .missing)
        #expect(fm.fileExists(atPath: home.appendingPathComponent("shared/paneler/SKILL.md").path))
    }

    @Test func aLinkWhoseCopyIsGoneReadsMissingAndInstallReplacesIt() throws {
        // npx skills add links Claude Code's folder to ~/.agents/skills/paneler;
        // removing that copy (Codex's) leaves Claude Code's link pointing at nothing.
        try fm.createDirectory(at: home.appendingPathComponent(".claude/skills"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent(".claude/skills/paneler"),
                                  withDestinationURL: home.appendingPathComponent(".agents/skills/paneler"))
        let claude = agentNamed("claude-code")
        #expect(installer.state(claude) == .missing)
        try installer.install(claude)
        #expect(installer.state(claude) == .installed)
        #expect((try? fm.destinationOfSymbolicLink(atPath: home.appendingPathComponent(".claude/skills/paneler").path)) == nil)
        // remove tidies a dangling link away too.
        try fm.removeItem(at: home.appendingPathComponent(".claude/skills/paneler"))
        try fm.createSymbolicLink(at: home.appendingPathComponent(".claude/skills/paneler"),
                                  withDestinationURL: home.appendingPathComponent("gone/paneler"))
        try installer.remove(claude)
        #expect((try? fm.destinationOfSymbolicLink(atPath: home.appendingPathComponent(".claude/skills/paneler").path)) == nil)
    }

    @Test func removeLeavesOtherFilesInTheFolder() throws {
        try write(skill, at: ".claude/skills/paneler/SKILL.md")
        try write("notes", at: ".claude/skills/paneler/notes.md")
        try installer.remove(agentNamed("claude-code"))
        #expect(!fm.fileExists(atPath: home.appendingPathComponent(".claude/skills/paneler/SKILL.md").path))
        #expect(fm.fileExists(atPath: home.appendingPathComponent(".claude/skills/paneler/notes.md").path))
    }

    @Test func listedShowsFoundAgentsAndNotClineForCodexsCopy() throws {
        try fm.createDirectory(at: home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        try installer.install(agentNamed("codex"))
        // Cline reads the same ~/.agents/skills, but hasn't run here.
        #expect(installer.listed().map(\.id) == ["codex"])
        // An agent that hasn't run here but already has the skill in its own folder shows.
        try write(skill, at: ".cursor/skills/paneler/SKILL.md")
        #expect(installer.listed().map(\.id) == ["codex", "cursor"])
    }

    // MARK: paneler agent-skill

    @Test func statusListsTheAgentsFoundAndEveryKnownId() throws {
        try fm.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let r = run("agent-skill.status")
        #expect(r.error == nil)
        #expect(states(r.data) == ["claude-code": "missing"])
        #expect((r.data?["known"] as? [String])?.count == AgentSkill.agents.count)
        #expect(r.data?["npx"] as? String == "npx skills add wkoutre/paneler")
    }

    @Test func installWritesForEveryAgentFoundAndTellsTheApp() throws {
        for d in [".claude", ".cursor"] { try fm.createDirectory(at: home.appendingPathComponent(d), withIntermediateDirectories: true) }
        let host = SkillHost(installer)
        let r = run("agent-skill.install", host: host)
        #expect(r.error == nil)
        #expect(r.data?["installed"] as? [String] == ["claude-code", "cursor"])
        #expect(states(r.data) == ["claude-code": "installed", "cursor": "installed"])
        #expect(host.changes == 1)
    }

    @Test func installWithNoAgentFoundSaysHowToNameOne() {
        let r = run("agent-skill.install")
        #expect(r.error?["code"] as? String == "NOT_AVAILABLE")
        #expect((r.error?["hint"] as? String)?.contains("--agents claude-code") == true)
    }

    @Test func installForANamedAgentThatHasntRunHere() throws {
        let r = run("agent-skill.install", ["agents": .string("codex, codex")])
        #expect(r.data?["installed"] as? [String] == ["codex"])
        #expect(fm.fileExists(atPath: home.appendingPathComponent(".agents/skills/paneler/SKILL.md").path))
    }

    @Test func installSkipsAnotherSkillUnlessNamed() throws {
        for d in [".claude", ".cursor"] { try fm.createDirectory(at: home.appendingPathComponent(d), withIntermediateDirectories: true) }
        try write("---\nname: other\n---\n", at: ".cursor/skills/paneler/SKILL.md")
        let r = run("agent-skill.install")
        #expect(r.data?["installed"] as? [String] == ["claude-code"])
        #expect((r.data?["skipped"] as? [[String: Any]])?.first?["id"] as? String == "cursor")
        let named = run("agent-skill.install", ["agents": .string("cursor")])
        #expect(named.error?["code"] as? String == "IO_FAILED")
    }

    @Test func anUnknownAgentIsRefusedWithTheList() {
        let r = run("agent-skill.install", ["agents": .string("vim")])
        #expect(r.error?["code"] as? String == "BAD_INPUT")
        #expect((r.error?["hint"] as? String)?.contains("claude-code") == true)
        #expect(run("agent-skill.install", ["agents": .string(" , ")]).error?["code"] as? String == "BAD_INPUT")
    }

    @Test func removeTakesItFromEveryAgentThatHasIt() throws {
        try installer.install(agentNamed("claude-code"))
        try installer.install(agentNamed("goose"))
        let host = SkillHost(installer)
        let r = run("agent-skill.remove", host: host)
        #expect(r.data?["removed"] as? [String] == ["claude-code", "goose"])
        #expect(installer.state(agentNamed("claude-code")) == .missing)
        #expect(host.changes == 1)
        // Nothing left: nothing removed, and the app hears nothing.
        let again = SkillHost(installer)
        #expect(run("agent-skill.remove", host: again).data?["removed"] as? [String] == [])
        #expect(again.changes == 0)
    }

    @Test func aBuildWithoutTheSkillSaysToUseNpx() {
        let r = run("agent-skill.status", host: SkillHost(nil))
        #expect(r.error?["code"] as? String == "NOT_AVAILABLE")
        #expect((r.error?["hint"] as? String)?.contains("npx skills add wkoutre/paneler") == true)
    }
}
