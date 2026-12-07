import AppKit
import PerchCore
import SwiftUI

/// First run, and General › Show the Welcome Again: what Perch is, the one
/// permission, ready-made positions, your own position, and your AI agent.
struct WelcomeView: View {
    @ObservedObject var model: Model
    let actions: AppActions
    let close: () -> Void
    var initialStep = 0
    @State private var step = 0
    @State private var chosen: Set<String> = ["halves", "maximize"]
    @State private var added: String?
    @State private var commandMessage: String?

    static let steps = ["Welcome", "Permission", "Ready-made", "Your own", "Your agent"]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            HStack(spacing: DS.space2) {
                ForEach(Array(WelcomeView.steps.enumerated()), id: \.offset) { i, title in
                    Text(title)
                        .font(DS.caption.weight(i == step ? .semibold : .regular))
                        .foregroundStyle(i == step ? DS.accent : DS.muted)
                    if i < WelcomeView.steps.count - 1 { Text("·").foregroundStyle(DS.muted) }
                }
            }
            Group {
                switch step {
                case 0: intro
                case 1: permission
                case 2: readyMade
                case 3: yourOwn
                default: agent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                if step > 0 { Button("Back") { step -= 1 } }
                Spacer()
                if step < WelcomeView.steps.count - 1 {
                    Button(step == 0 ? "Get Started" : "Next") { step += 1 }
                        .buttonStyle(.perchPrimary)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { close() }
                        .buttonStyle(.perchPrimary)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(DS.space6)
        .frame(width: 600, height: 520)
        .background(DS.ground)
        .onAppear { step = initialStep }
    }

    var intro: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            Text("Windows exactly where you want them").font(.system(size: 26, weight: .bold)).foregroundStyle(DS.ink)
            Text("Perch moves the window you're using to a place you chose, with a keyboard shortcut.")
                .font(DS.body).foregroundStyle(DS.muted)
            HStack(alignment: .top, spacing: DS.space4) {
                idea("Positions", "A place for a window, like the left half or your browser's corner, with a shortcut.",
                     [Rect(x: 0, y: 0, w: 80, h: 100)])
                idea("Per display", "Each position knows where to go on each of your displays, at any resolution.",
                     [Rect(x: 100, y: 0, w: 60, h: 100)])
                idea("Press again", "A position can hold more than one place. Press its shortcut again to move to the next.",
                     [Rect(x: 0, y: 0, w: 107, h: 100), Rect(x: 0, y: 0, w: 53, h: 100)])
            }
        }
    }

    func idea(_ title: String, _ text: String, _ frames: [Rect]) -> some View {
        Card {
            FrameMap(display: Rect(x: 0, y: 0, w: 160, h: 100), frames: frames, width: 140)
            Text(title).font(DS.headline)
            Text(text).font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    var permission: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            Text("Allow Perch to move windows").font(DS.paneTitle).foregroundStyle(DS.ink)
            Text("macOS asks once. Perch uses this permission to see and move other apps' windows, and asks for nothing else: no screen recording, no keystrokes, no network.")
                .font(DS.body).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            Card {
                HStack {
                    Text("Move windows").font(DS.headline)
                    Spacer()
                    if model.accessibility {
                        StatusBadge(.ok, "Allowed")
                    } else {
                        StatusBadge(.fail, "Not allowed yet")
                    }
                }
                if !model.accessibility {
                    Text("In System Settings › Privacy & Security › Accessibility, turn on Perch. This page updates by itself.")
                        .font(DS.callout).foregroundStyle(DS.muted)
                    Button("Open Accessibility Settings") {
                        model.promptForAccessibility()
                        model.openAccessibilitySettings()
                    }
                    .buttonStyle(.perchPrimary)
                }
            }
        }
    }

    var readyMade: some View {
        VStack(alignment: .leading, spacing: DS.space3) {
            Text("Start with ready-made positions").font(DS.paneTitle).foregroundStyle(DS.ink)
            Text("They work on every display. Change or remove any of them later.").font(DS.body).foregroundStyle(DS.muted)
            ForEach(Presets.all, id: \.id) { set in
                let have = hasAll(set)
                Toggle(isOn: Binding(get: { have || chosen.contains(set.id) },
                                     set: { if $0 { chosen.insert(set.id) } else { chosen.remove(set.id) } })) {
                    HStack(spacing: DS.space3) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(set.name).font(DS.headline).foregroundStyle(DS.ink)
                            Text(set.summary).font(DS.caption).foregroundStyle(DS.muted)
                        }
                        Spacer()
                        if have { StatusBadge(.ok, "Added") }
                        KeyCaps(shortcut: set.positions.first?.shortcut)
                    }
                }
                .disabled(have)
            }
            HStack {
                Button("Add These") {
                    model.run("positions.presets.add", ["sets": .array(toAdd.map { .string($0) })], showsErrors: false) { result in
                        switch result {
                        case .success(let any):
                            let n = ((any as? [String: Any])?["added"] as? [Any])?.count ?? 0
                            added = n == 0 ? "You already have these." : "Added \(n) position\(n == 1 ? "" : "s"). Try one now: click any window and press its shortcut."
                        case .failure(let f): added = f.text
                        }
                    }
                }
                .disabled(toAdd.isEmpty)
                if let added { Text(added).font(DS.callout).foregroundStyle(DS.ink) }
            }
        }
    }

    /// Every position of the set is already in perch.json.
    func hasAll(_ set: Presets.Set) -> Bool {
        set.positions.allSatisfy { p in model.config.position(p.id) != nil }
    }

    var toAdd: [String] { Presets.all.filter { chosen.contains($0.id) && !hasAll($0) }.map(\.id) }

    var yourOwn: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            Text("Save a window's place as your own position").font(DS.paneTitle).foregroundStyle(DS.ink)
            Text("Put a window exactly where you like it, for example your browser on the left two thirds of your big display. Perch saves that exact place, and puts any window there with your shortcut.")
                .font(DS.body).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            Card {
                Text("A small panel shows which window it will save, live, as you click around. Nothing is saved until you press Save.")
                    .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
                Button("New Position…", action: actions.newPosition).buttonStyle(.perchPrimary)
            }
            Text("Later: New Position in Settings › Positions, or New Position From a Window in the menu bar.").font(DS.callout).foregroundStyle(DS.muted)
            Card {
                Text("Bring back a whole desk").font(DS.headline).foregroundStyle(DS.ink)
                Text("A layout remembers where all your apps go, like your browser on the left and Messages on the right, and puts every window back with one shortcut. Save one in Settings › Layouts.")
                    .font(DS.callout).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var agent: some View {
        VStack(alignment: .leading, spacing: DS.space4) {
            Text("Or let your AI agent set it up").font(DS.paneTitle).foregroundStyle(DS.ink)
            Text("Everything in Perch is also a `perch` command, so Claude Code, Codex or any agent can arrange your positions for you.")
                .font(DS.body).foregroundStyle(DS.muted).fixedSize(horizontal: false, vertical: true)
            Card {
                Text("1. Install the command").font(DS.headline)
                Button("Install the perch Command") { model.installCommand { commandMessage = $0 } }
                if let commandMessage { Text(commandMessage).font(DS.callout).textSelection(.enabled) }
                Text("2. Give your agent this").font(DS.headline)
                Text(GeneralPane.agentPrompt).font(DS.body).textSelection(.enabled)
                    .padding(DS.space3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: DS.radiusMd).fill(DS.cardRaised))
                Button("Copy Prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(GeneralPane.agentPrompt, forType: .string)
                }
            }
        }
    }
}
