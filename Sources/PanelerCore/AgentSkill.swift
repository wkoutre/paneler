import Foundation

/// The Paneler skill (skills/paneler/SKILL.md, bundled in the app at
/// Contents/Resources/skills/paneler/SKILL.md) and the coding agents it can be
/// installed for. Install Skill on the Agents page, the tour's step and
/// `paneler agent-skill install` all write it here.
///
/// It writes nothing over a skill that isn't Paneler's: a `paneler` folder
/// whose SKILL.md names another skill, or has none, is left alone.
public enum AgentSkill {
    /// A coding agent that reads skills from a folder in the home folder.
    public struct CodingAgent: Sendable, Equatable, Hashable {
        /// The id the command takes, as https://github.com/vercel-labs/skills names it.
        public let id: String
        public let name: String
        /// A folder, relative to the home folder, that exists once the agent has run.
        public let detect: String
        /// Where the agent reads its personal skills, relative to the home folder.
        public let skills: String
    }

    /// The agents Paneler installs for, with the folders vercel-labs/skills
    /// uses for a global install (its agent table, December 2026; the same
    /// table betterlink uses).
    public static let agents: [CodingAgent] = [
        CodingAgent(id: "claude-code", name: "Claude Code", detect: ".claude", skills: ".claude/skills"),
        CodingAgent(id: "codex", name: "Codex", detect: ".codex", skills: ".agents/skills"),
        CodingAgent(id: "cursor", name: "Cursor", detect: ".cursor", skills: ".cursor/skills"),
        CodingAgent(id: "gemini-cli", name: "Gemini CLI", detect: ".gemini", skills: ".gemini/skills"),
        CodingAgent(id: "github-copilot", name: "GitHub Copilot", detect: ".copilot", skills: ".copilot/skills"),
        CodingAgent(id: "opencode", name: "OpenCode", detect: ".config/opencode", skills: ".config/opencode/skills"),
        CodingAgent(id: "windsurf", name: "Windsurf", detect: ".codeium/windsurf", skills: ".codeium/windsurf/skills"),
        CodingAgent(id: "amp", name: "Amp", detect: ".config/amp", skills: ".config/agents/skills"),
        CodingAgent(id: "goose", name: "Goose", detect: ".config/goose", skills: ".config/goose/skills"),
        CodingAgent(id: "cline", name: "Cline", detect: ".cline", skills: ".agents/skills"),
    ]

    public static let name = "paneler"

    /// `npx skills add` for the public repository: for another agent or Mac.
    public static let npxCommand = "npx skills add wkoutre/paneler"

    public enum State: String, Sendable, Encodable {
        /// This copy of Paneler's skill is there.
        case installed
        /// An older or newer Paneler skill is there; installing replaces it.
        case outdated
        case missing
        /// A `paneler` folder holding something else, left alone.
        case other
    }

    /// The skill's name from its front matter (`name: paneler`), nil without one.
    public static func frontMatterName(_ text: String) -> String? {
        guard text.hasPrefix("---\n"),
              let end = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex) else { return nil }
        for line in text[text.index(text.startIndex, offsetBy: 4)..<end.lowerBound].split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "name" {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// Where the skill goes. A test run (PANELER_HOME set) never touches agents'
    /// real folders: it uses PANELER_SKILL_HOME, or a home inside the test settings folder.
    public static func home(environment env: [String: String], real: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let skill = env["PANELER_SKILL_HOME"], !skill.isEmpty { return URL(fileURLWithPath: skill, isDirectory: true) }
        if let test = env["PANELER_HOME"], !test.isEmpty {
            let expanded = (test as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true).appendingPathComponent("agent-home", isDirectory: true)
        }
        return real
    }

    /// Reads and writes the skill in one home folder.
    public struct Installer: Sendable {
        public let home: URL
        /// The bundled SKILL.md.
        public let skill: String

        public init(home: URL, skill: String) {
            self.home = home
            self.skill = skill
        }

        public func folder(_ agent: CodingAgent) -> URL {
            home.appendingPathComponent(agent.skills).appendingPathComponent(AgentSkill.name)
        }

        public func detected(_ agent: CodingAgent) -> Bool {
            FileManager.default.fileExists(atPath: home.appendingPathComponent(agent.detect).path)
        }

        public func state(_ agent: CodingAgent) -> State {
            let dir = folder(agent)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) else { return .missing }
            guard isDir.boolValue, let text = try? String(contentsOf: dir.appendingPathComponent("SKILL.md"), encoding: .utf8) else { return .other }
            if text == skill { return .installed }
            return AgentSkill.frontMatterName(text) == AgentSkill.name ? .outdated : .other
        }

        func othersSkill(_ agent: CodingAgent) -> PanelerError {
            PanelerError(.ioFailed, "\(folder(agent).path) holds a skill that isn't Paneler's, so it was left alone.",
                         hint: "Move that folder away, then run `paneler agent-skill install --agents \(agent.id)`.")
        }

        /// A `paneler` link whose copy is gone (`npx skills add` links some agents'
        /// folders to ~/.agents/skills/paneler, and removing that copy leaves the
        /// links). It reads as missing, and holds nothing to lose.
        func danglingLink(_ agent: CodingAgent) -> Bool {
            let path = folder(agent).path
            return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
                && !FileManager.default.fileExists(atPath: path)
        }

        public func install(_ agent: CodingAgent) throws {
            let dir = folder(agent)
            if state(agent) == .other { throw othersSkill(agent) }
            do {
                if danglingLink(agent) { try FileManager.default.removeItem(at: dir) }
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try Data(skill.utf8).write(to: dir.appendingPathComponent("SKILL.md"), options: .atomic)
            } catch {
                throw PanelerError(.ioFailed, "Couldn't write \(dir.path): \(error.localizedDescription)",
                                   hint: "Check that the folder is yours and writable, then run `paneler agent-skill install --agents \(agent.id)`.")
            }
        }

        /// Removes Paneler's skill. A `paneler` folder that is a link (as
        /// `npx skills add` makes for some agents) loses only the link.
        public func remove(_ agent: CodingAgent) throws {
            let fm = FileManager.default
            let dir = folder(agent)
            switch state(agent) {
            case .missing:
                if danglingLink(agent) { try? fm.removeItem(at: dir) }
                return
            case .other: throw othersSkill(agent)
            case .installed, .outdated:
                do {
                    if (try? fm.destinationOfSymbolicLink(atPath: dir.path)) != nil {
                        try fm.removeItem(at: dir)
                        return
                    }
                    try fm.removeItem(at: dir.appendingPathComponent("SKILL.md"))
                    if (try? fm.contentsOfDirectory(atPath: dir.path))?.isEmpty == true { try fm.removeItem(at: dir) }
                } catch {
                    throw PanelerError(.ioFailed, "Couldn't remove \(dir.path): \(error.localizedDescription)",
                                       hint: "Check that the folder is yours, then run `paneler agent-skill remove --agents \(agent.id)`.")
                }
            }
        }

        /// Replaces every older Paneler skill with this copy's, so an installed
        /// skill follows the app's updates. Returns the agents updated.
        @discardableResult
        public func refreshOutdated() -> [CodingAgent] {
            AgentSkill.agents.filter { state($0) == .outdated && (try? install($0)) != nil }
        }

        /// The agents worth showing: each one found here, and one that hasn't run
        /// here only when the skill sits in a folder no found agent reads (Cline
        /// shares Codex's ~/.agents/skills, so Codex's copy must not make Cline
        /// look installed).
        public func listed() -> [CodingAgent] {
            let found = AgentSkill.agents.filter(detected)
            let foundFolders = Set(found.map(\.skills))
            return AgentSkill.agents.filter { agent in
                found.contains(agent) || (state(agent) != .missing && !foundFolders.contains(agent.skills))
            }
        }

        public func report(_ agent: CodingAgent) -> AgentSkillEntry {
            AgentSkillEntry(id: agent.id, name: agent.name, detected: detected(agent), folder: folder(agent).path, state: state(agent))
        }
    }
}

/// One coding agent in `paneler agent-skill status`.
public struct AgentSkillEntry: Encodable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let detected: Bool
    public let folder: String
    public let state: AgentSkill.State
}

/// What `paneler agent-skill …` answers.
public struct AgentSkillReport: Encodable, Sendable {
    public let skill: String
    public let agents: [AgentSkillEntry]
    /// Every agent id Paneler can install for.
    public let known: [String]
    /// For another agent or Mac.
    public let npx: String
    public var installed: [String]?
    public var skipped: [Skipped]?
    public var removed: [String]?

    public struct Skipped: Encodable, Sendable {
        public let id: String
        public let reason: String
    }
}

// `paneler agent-skill status|install|remove`.
extension Agent {
    static let skillCommands = ["agent-skill.status", "agent-skill.install", "agent-skill.remove"]

    static var agentIds: String { AgentSkill.agents.map(\.id).joined(separator: ", ") }

    func agentSkill(_ command: String, _ input: Input) throws -> AgentSkillReport {
        guard let installer = host.agentSkill else {
            throw PanelerError(.notAvailable, "This copy of Paneler was built without its skill (Contents/Resources/skills/paneler/SKILL.md).",
                               hint: "Run `\(AgentSkill.npxCommand)` in Terminal instead, or open a release build of Paneler and run `paneler agent-skill install`.")
        }
        let named = try Agent.skillAgents(input)
        func report() -> AgentSkillReport {
            AgentSkillReport(skill: AgentSkill.name, agents: installer.listed().map(installer.report),
                             known: AgentSkill.agents.map(\.id), npx: AgentSkill.npxCommand)
        }
        switch command {
        case "agent-skill.status":
            return report()
        case "agent-skill.install":
            let targets = named ?? AgentSkill.agents.filter(installer.detected)
            guard !targets.isEmpty else {
                throw PanelerError(.notAvailable, "No coding agent was found in your home folder.",
                                   hint: "Name one, such as `paneler agent-skill install --agents claude-code`. Agents: \(Agent.agentIds).")
            }
            // A folder holding another skill is refused when named, and skipped (and said so) otherwise.
            if named != nil, let taken = targets.first(where: { installer.state($0) == .other }) {
                throw installer.othersSkill(taken)
            }
            var installed: [String] = [], skipped: [AgentSkillReport.Skipped] = []
            defer { if !installed.isEmpty { host.agentSkillChanged() } }
            for a in targets {
                if installer.state(a) == .other {
                    skipped.append(.init(id: a.id, reason: "\(installer.folder(a).path) holds a skill that isn't Paneler's."))
                    continue
                }
                do {
                    try installer.install(a)
                    installed.append(a.id)
                } catch let e as PanelerError where named == nil {
                    skipped.append(.init(id: a.id, reason: e.message))
                }
            }
            var r = report()
            r.installed = installed
            r.skipped = skipped
            return r
        case "agent-skill.remove":
            let targets = named ?? AgentSkill.agents.filter { [.installed, .outdated].contains(installer.state($0)) }
            var removed: [String] = []
            defer { if !removed.isEmpty { host.agentSkillChanged() } }
            for a in targets {
                let had = installer.state(a) != .missing
                try installer.remove(a)
                if had { removed.append(a.id) }
            }
            var r = report()
            r.removed = removed
            return r
        default:
            throw PanelerError(.unknownCommand, "Unknown command \(command).")
        }
    }

    /// `agents`, as "claude-code,codex"; nil when not given.
    static func skillAgents(_ input: Input) throws -> [AgentSkill.CodingAgent]? {
        guard let s = try input.string("agents") else { return nil }
        var out: [AgentSkill.CodingAgent] = []
        for word in s.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !word.isEmpty {
            guard let a = AgentSkill.agents.first(where: { $0.id == word }) else {
                throw PanelerError(.badInput, "There is no agent \(word).", hint: "Agents: \(agentIds). Run `paneler agent-skill status` to see the ones found here.")
            }
            if !out.contains(a) { out.append(a) }
        }
        guard !out.isEmpty else {
            throw PanelerError(.badInput, "Name at least one agent.", hint: "Agents: \(agentIds).")
        }
        return out
    }
}
