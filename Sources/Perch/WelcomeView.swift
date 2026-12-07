import AppKit
import PerchCore
import SwiftUI

/// First run, and General › Show the Welcome Again: what Perch is, the one
/// permission, ready-made positions, your own position, and your AI agent.
/// Laid out like betterlink's tour: a heading with Skip, one centred step
/// (tile, title, what it is for, the card to act in), then dots and buttons.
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
    static let size = CGSize(width: 640, height: 580)

    var body: some View {
        VStack(spacing: 0) {
            header
            ViewThatFits(in: .vertical) {
                page
                ScrollView { page }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(step)
            .transition(.opacity)
            footer
        }
        .frame(width: WelcomeView.size.width, height: WelcomeView.size.height)
        .background(DS.Palette.canvas)
        .dsDefaults()
        .onAppear { step = initialStep }
    }

    private var header: some View {
        ZStack {
            Text("Welcome to Perch")
                .font(DS.TextStyle.headline)
                .foregroundStyle(DS.Palette.textTertiary)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                if step < WelcomeView.steps.count - 1 {
                    Button("Skip") { close() }
                        .buttonStyle(.dsGhost)
                        .keyboardShortcut(.cancelAction)
                        .help("Show the welcome again any time from General.")
                }
            }
            .padding(.horizontal, DS.Space.space4)
        }
        .frame(height: 52)
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(0..<WelcomeView.steps.count, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? DS.Palette.accent : DS.Palette.border)
                        .frame(width: i == step ? 16 : 6, height: 6)
                }
            }
            .animation(DS.Motion.fast, value: step)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of \(WelcomeView.steps.count): \(WelcomeView.steps[step])")
            HStack {
                if step > 0 {
                    Button("Back") { go(step - 1) }.buttonStyle(.dsSecondaryLarge)
                }
                Spacer()
                if step < WelcomeView.steps.count - 1 {
                    Button(step == 0 ? "Get Started" : "Continue") { go(step + 1) }
                        .buttonStyle(.dsPrimaryLarge)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { close() }
                        .buttonStyle(.dsPrimaryLarge)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, DS.Space.space8)
        .frame(height: 72)
    }

    private func go(_ to: Int) {
        withAnimation(DS.Motion.fast) { step = to }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0: intro
        case 1: permission
        case 2: readyMade
        case 3: yourOwn
        default: agent
        }
    }

    /// Tile (or the app icon), title, what the step is for, then its card.
    private func stepPage<Control: View>(symbol: String?, tile: Color, title: String, text: String,
                                         @ViewBuilder control: () -> Control) -> some View {
        VStack(spacing: DS.Space.space3) {
            if let symbol {
                NavTile(symbol: symbol, color: tile, size: 44).padding(.bottom, DS.Space.space1)
            } else {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
            }
            Text(title)
                .font(DS.TextStyle.title1).tracking(DS.TextStyle.title1Tracking)
                .foregroundStyle(DS.Palette.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey(text))
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 480)
            control()
                .padding(.top, DS.Space.space2)
        }
        .padding(.horizontal, DS.Space.space8)
        .padding(.vertical, DS.Space.space2)
        .frame(maxWidth: .infinity)
    }

    var intro: some View {
        stepPage(symbol: nil, tile: .clear, title: "Windows exactly where you want them",
                 text: "Perch moves the window you're using to a place you chose, with a keyboard shortcut.") {
            HStack(alignment: .top, spacing: DS.Space.space3) {
                idea("Positions", "A place for a window, like the left half, with a shortcut.",
                     [Rect(x: 0, y: 0, w: 80, h: 100)])
                idea("Per display", "Each position knows where to go on each display, at any resolution.",
                     [Rect(x: 100, y: 0, w: 60, h: 100)])
                idea("Press again", "Press a shortcut again to move to its next place.",
                     [Rect(x: 0, y: 0, w: 107, h: 100), Rect(x: 0, y: 0, w: 53, h: 100)])
            }
            // As tall as the tallest card's words, all three the same height.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    func idea(_ title: String, _ text: String, _ frames: [Rect]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            FrameMap(display: Rect(x: 0, y: 0, w: 160, h: 100), frames: frames, width: 146)
            Text(title).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
            Text(text).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.space3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelCard()
    }

    var permission: some View {
        stepPage(symbol: "lock.open.fill", tile: DS.Palette.tileRose, title: "Allow Perch to move windows",
                 text: "macOS asks once. Perch uses this permission to see and move other apps' windows, and asks for nothing else: no screen recording, no keystrokes, no network.") {
            Card {
                HStack {
                    Text("Move windows").font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                    Spacer()
                    if model.accessibility {
                        StatusBadge(.ok, "Allowed")
                    } else {
                        StatusBadge(.fail, "Not allowed yet")
                    }
                }
                if !model.accessibility {
                    Text("In System Settings › Privacy & Security › Accessibility, turn on Perch. This page updates by itself.")
                        .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Button("Open Accessibility Settings") {
                        model.promptForAccessibility()
                        model.openAccessibilitySettings()
                    }
                    .buttonStyle(.dsPrimary)
                }
            }
            .frame(maxWidth: 440)
        }
    }

    var readyMade: some View {
        stepPage(symbol: "rectangle.split.2x1.fill", tile: DS.Palette.tileSky, title: "Start with ready-made positions",
                 text: "They work on every display. Change or remove any of them later.") {
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                DSSection {
                    ForEach(Presets.all, id: \.id) { set in
                        let have = hasAll(set)
                        HStack(spacing: DS.Space.space3) {
                            Toggle(isOn: Binding(get: { have || chosen.contains(set.id) },
                                                 set: { if $0 { chosen.insert(set.id) } else { chosen.remove(set.id) } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(set.name).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text)
                                    Text(set.summary).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                                }
                            }
                            .toggleStyle(.dsCheckbox)
                            .disabled(have)
                            Spacer()
                            if have { StatusBadge(.ok, "Added") }
                            KeyCaps(shortcut: set.positions.first?.shortcut)
                        }
                    }
                }
                VStack(spacing: DS.Space.space2) {
                    Button("Add These") {
                        model.run("positions.presets.add", ["sets": .array(toAdd.map { .string($0) })], showsErrors: false) { result in
                            switch result {
                            case .success(let any):
                                let n = ((any as? [String: Any])?["added"] as? [Any])?.count ?? 0
                                added = n == 0 ? "You already have these." : "Added \(n) position\(n == 1 ? "" : "s"). Try one now: click any window and press its shortcut."
                            case .failure(let f): added = f.guiText
                            }
                        }
                    }
                    .disabled(toAdd.isEmpty)
                    if let added { Note(text: added) }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 480)
        }
    }

    /// Every position of the set is already in perch.json.
    func hasAll(_ set: Presets.Set) -> Bool {
        set.positions.allSatisfy { p in model.config.position(p.id) != nil }
    }

    var toAdd: [String] { Presets.all.filter { chosen.contains($0.id) && !hasAll($0) }.map(\.id) }

    var yourOwn: some View {
        stepPage(symbol: "macwindow.badge.plus", tile: DS.Palette.tileTeal, title: "Save a window's place as your own",
                 text: "Put a window exactly where you like it, for example your browser on the left two thirds of your big display. Perch saves that exact place, and puts any window there with your shortcut.") {
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                Card {
                    Text("Save one window's place").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                    Text("A small panel shows which window it will save, live, as you click around. Nothing is saved until you press Save.")
                        .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Button("New Position…", action: actions.newPosition)
                }
                Card {
                    Text("Bring back a whole desk").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                    Text("A layout remembers where all your apps go and puts every window back with one shortcut. Save one in Settings › Layouts.")
                        .font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 480)
        }
    }

    var agent: some View {
        stepPage(symbol: "terminal.fill", tile: DS.Palette.tileViolet, title: "Or let your AI agent set it up",
                 text: "Everything in Perch is also a `perch` command, so Claude Code, Codex or any agent can arrange your positions for you.") {
            Card {
                Text("1. Install the command").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                Button("Install the perch Command") { model.installCommand { commandMessage = $0 } }
                if let commandMessage { Note(text: commandMessage) }
                Text("2. Give your agent this").font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                Quote(text: GeneralPane.agentPrompt)
                Button("Copy Prompt") { copyToPasteboard(GeneralPane.agentPrompt) }
            }
            .frame(maxWidth: 480)
        }
    }
}
