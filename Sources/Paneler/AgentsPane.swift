import PanelerCore
import SwiftUI

/// Settings › Agents: how to hand Paneler to a coding agent. Everything the
/// window does is also a `paneler` command, so this page installs the command,
/// gives the prompt that starts an agent off, and lists tasks worth handing
/// over instead of clicking through the window.
struct AgentsPane: View {
    @ObservedObject var model: Model
    @State private var commandMessage: String?

    /// What to paste into an agent's chat. Also the tour's `agentSetup` step.
    static let prompt = """
    I use Paneler, a Mac app that snaps windows to places I define, with my own shortcuts. Set it up for me with `paneler`: run `paneler --llms` to learn the commands and `paneler doctor` to see what needs fixing. \
    Then ask me how I like my windows arranged on each display, and add positions with shortcuts. Check each with `paneler snap <position> --dry-run`, and change paneler.json only through the paneler command.
    """

    /// Things to ask an agent for, each something the window does in several
    /// steps or can't do in one place.
    static let tasks: [(task: String, uses: String)] = [
        ("Make me left half, right half and center positions with Control Option arrow shortcuts, on every display I have.",
         "paneler positions presets add"),
        ("Bring my window positions over from BetterTouchTool.",
         "paneler import btt"),
        ("Save how my windows are arranged now as a layout called Coding, and put it back by itself when I plug in my studio display.",
         "paneler layouts save"),
        ("My Left half shortcut does nothing. Find out why and fix it.",
         "paneler doctor"),
        ("Give me a shortcut that moves the front window to my other display.",
         "paneler shortcuts set next-display"),
        ("Share my positions with my other Mac through iCloud Drive.",
         "paneler sync folder"),
        ("Make snapped windows glide into place, a bit quicker than the default.",
         "paneler animation set"),
        ("In Mail, press Archive for me.",
         "paneler ui press"),
    ]

    var body: some View {
        PageHeader(title: "Agents",
                   subtitle: "Everything in Paneler is also a `paneler` command, so a coding agent such as Claude Code or Codex can set it up and change it for you.")
        DSSection("Command") {
            HStack(alignment: .center, spacing: DS.Space.space4) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Space.space2) {
                        Text("The paneler command").font(DS.TextStyle.body).foregroundStyle(DS.Palette.text).fixedSize()
                        if let check = commandCheck { StatusBadge(check.status, check.status == .ok ? "Installed" : "Needs a fix") }
                    }
                    Text(commandDetail).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DS.Space.space2)
                Group {
                    if commandCheck?.status == .ok {
                        Button("Reinstall") { install() }
                    } else {
                        Button("Install Command") { install() }.buttonStyle(.dsPrimary)
                    }
                }
                .fixedSize()
            }
            if let m = commandMessage { Note(text: m) }
        } footer: {
            Text("The command ships inside Paneler. Installing links it into ~/.local/bin, so `paneler` works in any terminal your agent opens.")
        }
        DSSection("Skill") {
            AgentSkillRows(model: model)
        } footer: {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
                Text("For another agent or Mac, run `\(AgentSkill.npxCommand)` in Terminal.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.space2)
                CopyButton(title: "Copy Command", text: AgentSkill.npxCommand).fixedSize()
            }
        }
        DSSection("Prompt") {
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                Quote(text: Self.prompt)
                HStack {
                    Text("Paste this into your agent's chat to start.")
                        .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                    Spacer()
                    CopyButton(title: "Copy Prompt", text: Self.prompt).buttonStyle(.dsPrimary)
                }
            }
        }
        DSSection("Things to ask your agent") {
            ForEach(Self.tasks, id: \.task) { item in
                AgentTaskRow(task: item.task, uses: item.uses)
            }
        } footer: {
            Text("Say it in your own words. Your agent finds the commands with `paneler --llms`.")
        }
        DSSection("Tips") {
            Tip(text: "Want Paneler's commands as tools instead? `paneler mcp add` adds Paneler as an MCP server for Claude Code, Cursor and others.")
            Tip(text: "Every command takes `--json`, and every error names the command that fixes it, so an agent can recover by itself.")
            Tip(text: "`paneler snap <position> --dry-run` says where a window would go without moving it, so your agent can check its work before it moves anything.")
            Tip(text: "Your agent can press buttons in other apps too, with the permission Paneler already has: `paneler ui list --app Mail` reads every control as text, with no screenshot.")
            Tip(text: "`paneler tour status` lists every feature with the command that does the same, and `paneler changelog list` says what changed lately.")
        }
        .onAppear { model.refreshSkill() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshSkill() }
    }

    private func install() {
        model.installCommand { message in
            commandMessage = message
            model.checkHealth()
        }
    }

    private var commandCheck: HealthCheck? { model.health?.checks.first { $0.id == "command" } }

    private var commandDetail: String {
        guard let check = commandCheck else { return "Lets your agent run Paneler from any terminal." }
        return check.status == .ok ? "Your agent (and you) can run `paneler` in any terminal." : check.summary
    }
}

/// The coding agents on this Mac and whether each has the Paneler skill, with
/// Install Skill for all of them: the Agents page's Skill section and the
/// tour's `installSkill` control (whoever shows it reads `agent-skill status`
/// first, with `model.refreshSkill()`). Every button runs the `agent-skill`
/// command the CLI runs.
struct AgentSkillRows: View {
    @ObservedObject var model: Model

    /// A Group, so a DSSection draws each agent as its own row.
    var body: some View {
        Group {
            if let rows = model.skillRows {
                if rows.isEmpty {
                    Text("No coding agent found on this Mac. Once Claude Code, Codex, Cursor or another agent has run here, it shows up in this list.")
                        .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(rows) { row in
                    HStack(alignment: .center, spacing: DS.Space.space4) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: DS.Space.space2) {
                                Text(row.name).font(DS.TextStyle.body).foregroundStyle(DS.Palette.text).fixedSize()
                                badge(row.state)
                            }
                            Text(row.folder).font(DS.TextStyle.code).foregroundStyle(DS.Palette.textTertiary)
                                .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: DS.Space.space2)
                        Group {
                            switch row.state {
                            case "installed": Button("Remove") { model.removeSkill(row.id) }
                            case "outdated": Button("Update") { model.installSkill([row.id]) }
                            case "missing": Button("Install") { model.installSkill([row.id]) }
                            default: EmptyView()
                            }
                        }
                        .fixedSize()
                    }
                }
                if !rows.isEmpty {
                    HStack(alignment: .center, spacing: DS.Space.space2) {
                        Text("Your agent then knows Paneler in every chat, and installs it on a Mac that doesn't have it.")
                            .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DS.Space.space2)
                        Button("Install Skill") { model.installSkill(model.skillToInstall) }
                            .buttonStyle(.dsPrimary)
                            .disabled(model.skillToInstall.isEmpty)
                            .fixedSize()
                    }
                }
            } else {
                Text(model.skillProblem ?? "Looking for coding agents…")
                    .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            if model.skillRows != nil, let problem = model.skillProblem { Note(text: problem, isError: true) }
        }
    }

    @ViewBuilder private func badge(_ state: String) -> some View {
        switch state {
        case "installed": StatusBadge(.ok, "Installed")
        case "outdated": StatusBadge(.warn, "Older version")
        case "other": StatusBadge(.warn, "Another skill named paneler")
        default: EmptyView()
        }
    }
}

/// One thing to ask an agent for, the command it will likely reach for, and
/// a button that copies the ask.
private struct AgentTaskRow: View {
    let task: String
    let uses: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("“\(task)”").foregroundStyle(DS.Palette.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(uses).font(DS.TextStyle.code).foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer(minLength: DS.Space.space2)
            Button {
                copyToPasteboard(task)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: DS.text(11), weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(copied ? DS.Palette.success : DS.Palette.textTertiary)
            .help("Copy this ask")
            .accessibilityLabel(copied ? "Copied" : "Copy this ask")
        }
    }
}

/// A tip: a small lightbulb and one or two sentences, with `code` in the
/// code face.
private struct Tip: View {
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
            Image(systemName: "lightbulb").imageScale(.small).foregroundStyle(DS.Palette.textTertiary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(text)).foregroundStyle(DS.Palette.textSecondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A button that copies text and says so for two seconds.
struct CopyButton: View {
    let title: String
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            copyToPasteboard(text)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
        } label: {
            Label(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
    }
}
