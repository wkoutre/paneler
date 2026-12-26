import AppKit
import PanelerCore
import SwiftUI

// The tour's one look, whichever way it was opened (docs/tour.md): a tile, a
// title, a few sentences, at most one card to act in, and the command that
// does the same. The first run, What's New and the replay all draw their
// steps with TourStepPage, in the tour window.

@MainActor
enum TourLayout {
    /// The tour window. Every step fits it with its card: the snapshots'
    /// fit.txt measures each one ("too tall" is a bug); a taller one scrolls.
    static var window: CGSize { WindowSize.fitted(660, 680) }
    /// The height a step has between the header and the footer.
    static var stepHeight: CGFloat { window.height - header - footer }
    static var column: CGFloat { DS.scaled(500) }
    /// Not narrower for small text: the topic cards' text wouldn't fit in it.
    static var wideColumn: CGFloat { max(580, DS.scaled(580)) }
    static var header: CGFloat { DS.scaled(52) }
    static var footer: CGFloat { DS.scaled(72) }
    static var tile: CGFloat { DS.scaled(44) }
}

extension TourTile {
    var color: Color {
        switch self {
        case .tileSky: DS.Palette.tileSky
        case .tileTeal: DS.Palette.tileTeal
        case .tileViolet: DS.Palette.tileViolet
        case .tileRose: DS.Palette.tileRose
        case .tileNeutral: DS.Palette.tileNeutral
        case .success: DS.Palette.success
        }
    }
}

struct TourView: View {
    @ObservedObject var tour: TourModel
    @ObservedObject var model: Model
    let actions: AppActions
    /// What is drawn: the tour's own session, or a fixed one for snapshots.
    var fixed: TourSession?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let session = fixed ?? tour.session {
            content(session)
        } else {
            DS.Palette.canvas
        }
    }

    func content(_ session: TourSession) -> some View {
        VStack(spacing: 0) {
            header(session)
            ZStack {
                if let entry = session.entry {
                    TourStepPage(entry: entry) {
                        TourControlCard(step: entry.step, model: model, tour: tour, actions: actions)
                    }
                    .id(entry.id)
                    .transition(stepTransition)
                } else {
                    TourMoreList(topics: session.plan.more, opened: tour.opened) { tour.open(topic: $0) }
                        .id("more")
                        .transition(stepTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A step that scrolls stays between the header and the footer.
            .clipped()
            footer(session)
        }
        .frame(width: TourLayout.window.width, height: TourLayout.window.height)
        .background(DS.Palette.canvas)
        .dsDefaults()
        .animation(DS.Motion.still(reduceMotion, .easeOut(duration: 0.22)), value: session.place)
    }

    /// A step fades in, sliding a little from the side the person is heading to.
    private var stepTransition: AnyTransition {
        .asymmetric(insertion: .offset(x: tour.movedForward ? 28 : -28).combined(with: .opacity), removal: .opacity)
    }

    private func heading(_ session: TourSession) -> String {
        if let topic = session.detourTopic { return topic.title }
        switch session.plan.mode {
        case .welcome: return "Welcome to Paneler"
        case .whatsNew: return "What's New in Paneler"
        case .replay: return "The Paneler Tour"
        case .topic: return session.entry?.topic.title ?? "Paneler"
        }
    }

    private func header(_ session: TourSession) -> some View {
        ZStack {
            Text(heading(session))
                .font(DS.TextStyle.headline)
                .foregroundStyle(DS.Palette.textTertiary)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                // Skipping is always one click away and loses nothing: every
                // step stays under General › Tour and the menu bar.
                // On the last page there's nothing left to skip.
                Button(session.plan.mode == .welcome && !session.isLast ? "Skip Tour" : "Close") { tour.finish() }
                    .buttonStyle(.dsGhost)
                    .keyboardShortcut(.cancelAction)
                    .help("Every step stays in Settings › General › Tour, to open again.")
            }
            .padding(.horizontal, DS.Space.space4)
        }
        .frame(height: TourLayout.header)
    }

    private func nextTitle(_ session: TourSession) -> String {
        if case .detour = session.place, let p = session.progress, p.index == p.count - 1 { return "All Topics" }
        if session.isLast { return "Done" }
        if session.plan.mode == .welcome, session.place == .step(0) { return "Get Started" }
        return "Continue"
    }

    private func footer(_ session: TourSession) -> some View {
        ZStack {
            if let p = session.progress, p.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<p.count, id: \.self) { i in
                        Capsule()
                            .fill(i == p.index ? DS.Palette.accent : DS.Palette.border)
                            .frame(width: i == p.index ? 16 : 6, height: 6)
                    }
                }
                .motion(DS.Motion.fast, value: p.index)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(p.index + 1) of \(p.count)")
            }
            HStack {
                if session.canGoBack {
                    Button("Back") { tour.back() }.buttonStyle(.dsSecondaryLarge)
                }
                Spacer()
                Button(nextTitle(session)) { tour.next() }
                    .buttonStyle(.dsPrimaryLarge)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, DS.Space.space8)
        .frame(height: TourLayout.footer)
    }
}

/// One step: tile, title, what it is for, then the card to act in and the
/// command that does the same. Centred when it fits, scrolling when it doesn't.
struct TourStepPage<Control: View>: View {
    let entry: TourPlan.Entry
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .vertical) {
            TourStepContent(entry: entry) { control }
            ScrollView { TourStepContent(entry: entry) { control } }
                .scrollIndicators(.visible)
        }
    }
}

struct TourStepContent<Control: View>: View {
    let entry: TourPlan.Entry
    @ViewBuilder let control: Control

    var body: some View {
        VStack(spacing: DS.Space.space3) {
            if entry.topic.id == "welcome" {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: DS.scaled(64), height: DS.scaled(64)).accessibilityHidden(true)
            } else {
                NavTile(symbol: entry.step.symbol, color: entry.topic.tile.color, size: TourLayout.tile)
                    .padding(.bottom, DS.Space.space1)
            }
            if let note = entry.note {
                // Why this step is here again, as a word as well as a colour.
                TourBadge(text: note == .new ? "New" : "Updated")
            }
            Text(entry.step.title)
                .font(DS.TextStyle.title1).tracking(DS.TextStyle.title1Tracking)
                .foregroundStyle(DS.Palette.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if case .updated(let changed?) = entry.note {
                Text(changed)
                    .font(DS.TextStyle.bodyStrong)
                    .foregroundStyle(DS.Palette.text)
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: TourLayout.column)
            }
            Text(entry.step.body)
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: TourLayout.column)
            control
                .padding(.top, DS.Space.space2)
            TourCommandHint(step: entry.step)
        }
        .padding(.horizontal, DS.Space.space8)
        .padding(.vertical, DS.Space.space2)
        .frame(maxWidth: .infinity)
    }
}

/// "New" or "Updated", above a step's title in What's New.
struct TourBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Palette.accentText)
            .padding(.horizontal, DS.Space.space2)
            .padding(.vertical, 3)
            .background(Capsule().fill(DS.Palette.accentTint))
    }
}

/// The paneler command that does what the step's control does, to copy; or one
/// line saying why no command can.
struct TourCommandHint: View {
    let step: TourStep

    var body: some View {
        if let cli = step.cli {
            CommandHint(command: cli).fixedSize()
        } else if let why = step.cliWhy, step.control != nil {
            Text("No command for this step. \(why)")
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Palette.textTertiary)
                .multilineTextAlignment(.center)
        }
    }
}

/// After the essentials: everything else Paneler does, to open or leave.
struct TourMoreList: View {
    let topics: [TourTopic]
    let opened: Set<String>
    let open: (String) -> Void

    var body: some View {
        VStack(spacing: DS.Space.space3) {
            Text("There is more when you want it")
                .font(DS.TextStyle.title1).tracking(DS.TextStyle.title1Tracking)
                .foregroundStyle(DS.Palette.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Paneler is ready to snap. Open any of these now, or leave them: each stays in Settings › General › Tour, and nothing here is switched on until you do it.")
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineSpacing(4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: TourLayout.column)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Space.space3), GridItem(.flexible())], spacing: DS.Space.space3) {
                    ForEach(topics) { topic in
                        TourTopicCard(topic: topic, opened: opened.contains(topic.id)) { open(topic.id) }
                    }
                }
                .padding(.vertical, DS.Space.space2)
                .padding(.horizontal, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: TourLayout.wideColumn)
        .padding(.horizontal, DS.Space.space8)
        .padding(.top, DS.Space.space2)
    }
}

private struct TourTopicCard: View {
    let topic: TourTopic
    let opened: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: DS.Space.space3) {
                NavTile(symbol: topic.symbol, color: topic.tile.color, size: DS.scaled(28))
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title).font(DS.TextStyle.bodyStrong).foregroundStyle(DS.Palette.text).lineLimit(1)
                    Text(topic.summary).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        // Two lines tall even for a one-line summary, so every card matches.
                        .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: opened ? "checkmark" : "chevron.right")
                    .font(.system(size: DS.text(10), weight: .bold))
                    .foregroundStyle(opened ? DS.Palette.success : DS.Palette.textTertiary)
                    .frame(width: DS.scaled(10))
                    .accessibilityLabel(opened ? "Seen" : "")
            }
            .padding(.horizontal, DS.Space.space3)
            .padding(.vertical, DS.Space.space2)
            .frame(maxWidth: .infinity, minHeight: DS.scaled(62), alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous)
                .fill(hovering ? DS.Palette.hover : DS.Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous)
                .strokeBorder(DS.Palette.borderSubtle, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .motion(DS.Motion.fast, value: hovering)
    }
}

// MARK: Ways in

/// What's New, offered at the top of Settings after an update: one line that
/// opens the steps or dismisses them. Never a window of its own.
struct TourNewsBanner: View {
    @ObservedObject var tour: TourModel
    let actions: AppActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let news = tour.news
        if let first = news.first, tour.session == nil {
            HStack(alignment: .center, spacing: DS.Space.space2) {
                Image(systemName: "sparkles").foregroundStyle(DS.Palette.accentText).accessibilityHidden(true)
                Text("New in Paneler: \(first.step.title)\(news.count > 1 ? ", and \(news.count - 1) more" : "")")
                    .foregroundStyle(DS.Palette.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.space2)
                Button("Show Me") { actions.showTour(.whatsNew, nil) }.buttonStyle(.dsPrimary).fixedSize()
                Button { withAnimation(DS.Motion.still(reduceMotion, DS.Motion.fast)) { tour.catchUp() } } label: {
                    Image(systemName: "xmark").font(.system(size: DS.text(10), weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.textSecondary)
                .help("Dismiss. Every step stays in General › Tour.")
                .accessibilityLabel("Dismiss What's New")
            }
            .padding(DS.Space.space3)
            .background(RoundedRectangle(cornerRadius: DS.Radius.radiusMd, style: .continuous).fill(DS.Palette.accentTint))
            .transition(.opacity)
        }
    }
}

/// General › Tour: the tour again, What's New when there is any, or one topic.
struct TourSection: View {
    @ObservedObject var tour: TourModel
    let actions: AppActions

    var body: some View {
        DSSection("Tour") {
            // Two lines, so the buttons never squeeze the words at the
            // window's smallest width.
            VStack(alignment: .leading, spacing: DS.Space.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("The Paneler tour").foregroundStyle(DS.Palette.text)
                    Text(summary).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: DS.Space.space2) {
                    if !tour.news.isEmpty {
                        Button("What's New") { actions.showTour(.whatsNew, nil) }.buttonStyle(.dsPrimary).fixedSize()
                    }
                    Button("Show the Tour") { actions.showTour(.replay, nil) }.fixedSize()
                    DSSelect(accessibility: "Open a Topic") {
                        ForEach(TourRegistry.topics.filter { !Tour.applying($0, tour.met).isEmpty }) { topic in
                            Button(topic.title) { actions.showTour(.topic, topic.id) }
                        }
                    } label: {
                        Text("Open a Topic")
                    }
                    .frame(width: DS.scaled(160))
                    Spacer(minLength: 0)
                }
            }
        } footer: {
            CommandHint(command: "paneler tour status")
        }
    }

    private var summary: String {
        let new = tour.news.count
        if new > 0 { return "\(new) step\(new == 1 ? " is" : "s are") new since you last looked." }
        return "What Paneler does and how to set it up, a step at a time."
    }
}
