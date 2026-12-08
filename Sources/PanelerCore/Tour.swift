import Foundation

// Paneler's tour: one list of steps (Tour/tour.json, generated into
// TourRegistry) that the first-run flow, What's New and the replay all draw
// from, so they read and look the same. This file decides which steps a person
// sees and remembers which they have seen; the app draws them (docs/tour.md).

/// One screen of the tour: what a thing is for and, when there is something to
/// allow or switch on, the control to do it with.
public struct TourStep: Identifiable, Equatable, Sendable {
    /// What Paneler remembers a person saw. Never reused for another step.
    public let id: String
    /// Raised when the step changes enough to show it again, with `changed`.
    public let revision: Int
    public let title: String
    public let body: String
    /// What is different since the revision before, for people who saw that one.
    public let changed: String?
    public let symbol: String
    /// A picture shown instead of a control, on a step with nothing to set.
    public let figure: TourFigure?
    /// What the step shows as done or not yet.
    public let status: TourProbe?
    /// What the person can do on the step.
    public let control: TourControl?
    /// What this Mac needs for the step to apply.
    public let requires: TourCondition?
    /// The paneler command that does the same as the control.
    public let cli: String?
    /// Why no command does, when none does.
    public let cliWhy: String?

    public init(id: String, revision: Int, title: String, body: String, changed: String? = nil, symbol: String,
                figure: TourFigure? = nil, status: TourProbe? = nil, control: TourControl? = nil,
                requires: TourCondition? = nil, cli: String? = nil, cliWhy: String? = nil) {
        self.id = id; self.revision = revision; self.title = title; self.body = body; self.changed = changed
        self.symbol = symbol; self.figure = figure; self.status = status; self.control = control
        self.requires = requires; self.cli = cli; self.cliWhy = cliWhy
    }
}

/// A feature, and the steps that introduce it.
public struct TourTopic: Identifiable, Equatable, Sendable {
    public enum Tier: String, Sendable {
        /// Shown one after another on the first run: what snapping needs.
        case essential
        /// Offered at the end of the first run, to open or leave.
        case more
    }
    public let id: String
    public let title: String
    public let summary: String
    public let symbol: String
    public let tile: TourTile
    public let tier: Tier
    /// The Settings page where the feature lives (Page's raw value).
    public let page: String?
    public let steps: [TourStep]

    public init(id: String, title: String, summary: String, symbol: String, tile: TourTile, tier: Tier, page: String?, steps: [TourStep]) {
        self.id = id; self.title = title; self.summary = summary; self.symbol = symbol
        self.tile = tile; self.tier = tier; self.page = page; self.steps = steps
    }
}

/// Which steps this person has seen, and at which revision. Kept per Mac in
/// Paneler's own folder (tour.json beside local.json), never in the settings
/// folder: a paneler.json shared between Macs shouldn't mark the tour seen on
/// all of them. A PANELER_HOME has its own.
public struct TourSeen: Codable, Equatable, Sendable {
    public static let fileName = "tour.json"

    /// Step id to the revision seen.
    public var steps: [String: Int]
    /// The first-run flow was finished or skipped.
    public var welcomed: Bool

    public init(steps: [String: Int] = [:], welcomed: Bool = false) {
        self.steps = steps
        self.welcomed = welcomed
    }

    /// What this Mac has seen. With no file yet, a Mac that finished the
    /// welcome Paneler had before the tour (`welcomedBeforeTour`) has seen what
    /// that welcome showed (TourRegistry.seenBeforeTour), so its first What's
    /// New is what came after, not the whole tour.
    public static func load(from folder: URL, welcomedBeforeTour: Bool = false,
                            before: [String: Int] = TourRegistry.seenBeforeTour) -> TourSeen {
        let file = folder.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: file) else {
            return welcomedBeforeTour ? TourSeen(steps: before, welcomed: true) : TourSeen()
        }
        guard case .object(let raw)? = try? JSONDecoder().decode(JSONValue.self, from: data) else { return TourSeen() }
        var steps: [String: Int] = [:]
        // Anything that isn't a revision is dropped, not trusted.
        if case .object(let saved)? = raw["steps"] {
            for (id, revision) in saved {
                if case .number(let n) = revision, n >= 1, n == n.rounded(), n < 1e9 { steps[id] = Int(n) }
            }
        }
        var welcomed = false
        if case .bool(let b)? = raw["welcomed"] { welcomed = b }
        return TourSeen(steps: steps, welcomed: welcomed)
    }

    public func save(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try Files.writeAtomically(try Files.encoder.encode(self), to: folder.appendingPathComponent(Self.fileName))
    }

    public enum Standing: String, Sendable {
        /// Never shown.
        case new
        /// Shown, before the step changed.
        case updated
        case seen
    }

    public func standing(of step: TourStep) -> Standing {
        guard let revision = steps[step.id] else { return .new }
        return revision < step.revision ? .updated : .seen
    }

    public mutating func see(_ step: TourStep) {
        steps[step.id] = max(steps[step.id] ?? 0, step.revision)
    }

    /// Catches up with everything this Mac was offered: finishing or skipping
    /// the tour means the next What's New holds only what is added after
    /// today. A step for something this Mac lacks (`met`) stays unseen, so it
    /// is offered the day the Mac has it.
    public mutating func seeAll(in topics: [TourTopic], met: Set<TourCondition>) {
        for topic in topics { for step in Tour.applying(topic, met) { see(step) } }
        welcomed = true
    }

    public mutating func forget(_ step: TourStep) {
        steps[step.id] = nil
    }
}

/// The steps one showing of the tour goes through.
public struct TourPlan: Equatable, Sendable {
    public enum Mode: String, Sendable {
        /// The first run: the essential steps, then the rest to choose from.
        case welcome
        /// After an update: only the steps that are new or changed.
        case whatsNew = "new"
        /// The first run again, opened by hand.
        case replay
        /// One topic's steps.
        case topic
    }

    /// Why a step is in What's New.
    public enum Note: Equatable, Sendable {
        case new
        /// The step was seen before it changed; the text says what changed.
        case updated(String?)
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let topic: TourTopic
        public let step: TourStep
        public let note: Note?
        public var id: String { step.id }

        public init(topic: TourTopic, step: TourStep, note: Note? = nil) {
            self.topic = topic; self.step = step; self.note = note
        }
    }

    public let mode: Mode
    /// Shown one after another.
    public let steps: [Entry]
    /// Offered after them, each to open or leave (only steps that apply to this Mac).
    public let more: [TourTopic]

    public init(mode: Mode, steps: [Entry], more: [TourTopic] = []) {
        self.mode = mode; self.steps = steps; self.more = more
    }

    public var isEmpty: Bool { steps.isEmpty && more.isEmpty }
}

public enum Tour {
    /// The steps of a topic that apply to this Mac.
    public static func applying(_ topic: TourTopic, _ met: Set<TourCondition>) -> [TourStep] {
        topic.steps.filter { $0.requires.map(met.contains) ?? true }
    }

    /// What's New: the steps never seen, or seen before they changed, in the
    /// tour's order. Empty until the first run is over (that shows everything).
    public static func news(seen: TourSeen, met: Set<TourCondition>, topics: [TourTopic] = TourRegistry.topics) -> [TourPlan.Entry] {
        guard seen.welcomed else { return [] }
        var out: [TourPlan.Entry] = []
        for topic in topics {
            for step in applying(topic, met) {
                switch seen.standing(of: step) {
                case .new: out.append(.init(topic: topic, step: step, note: .new))
                case .updated: out.append(.init(topic: topic, step: step, note: .updated(step.changed)))
                case .seen: break
                }
            }
        }
        return out
    }

    /// The plan for one showing, or nil when there is nothing to show (no such
    /// topic, or nothing new).
    public static func plan(_ mode: TourPlan.Mode, topic: String? = nil, seen: TourSeen, met: Set<TourCondition>,
                            topics: [TourTopic] = TourRegistry.topics) -> TourPlan? {
        let plan: TourPlan
        switch mode {
        case .welcome, .replay:
            var steps: [TourPlan.Entry] = []
            var more: [TourTopic] = []
            for t in topics {
                let applying = applying(t, met)
                if applying.isEmpty { continue }
                switch t.tier {
                case .essential: steps += applying.map { .init(topic: t, step: $0) }
                case .more: more.append(TourTopic(id: t.id, title: t.title, summary: t.summary, symbol: t.symbol, tile: t.tile,
                                                  tier: t.tier, page: t.page, steps: applying))
                }
            }
            plan = TourPlan(mode: mode, steps: steps, more: more)
        case .whatsNew:
            plan = TourPlan(mode: mode, steps: news(seen: seen, met: met, topics: topics))
        case .topic:
            guard let t = topics.first(where: { $0.id == topic }) else { return nil }
            plan = TourPlan(mode: mode, steps: applying(t, met).map { .init(topic: t, step: $0) })
        }
        return plan.isEmpty ? nil : plan
    }

    /// What to show by itself when Paneler starts: the first run, once. What's
    /// New is never shown unasked; the menu and Settings offer it
    /// (docs/tour.md). `override` is PANELER_TOUR, a development aid: off,
    /// welcome or new (new shows What's New when there is any).
    public static func modeAtLaunch(seen: TourSeen, override: String? = nil) -> TourPlan.Mode? {
        switch override {
        case "off": return nil
        case "welcome": return .welcome
        case "new": return .whatsNew
        default: return seen.welcomed ? nil : .welcome
        }
    }
}

/// Where a person is in a plan. Pure, so going forward and back is tested
/// without a window.
public struct TourSession: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// A step of the plan.
        case step(Int)
        /// The list of further topics.
        case more
        /// A step of one of those topics, opened from the list.
        case detour(topic: Int, step: Int)
    }

    public let plan: TourPlan
    public private(set) var place: Place

    public init?(_ plan: TourPlan) {
        guard !plan.isEmpty else { return nil }
        self.plan = plan
        place = plan.steps.isEmpty ? .more : .step(0)
    }

    /// The step on screen, or nil on the list of further topics.
    public var entry: TourPlan.Entry? {
        switch place {
        case .step(let i): return plan.steps[i]
        case .more: return nil
        case .detour(let t, let s): return .init(topic: plan.more[t], step: plan.more[t].steps[s])
        }
    }

    /// The topic whose steps are open from the list.
    public var detourTopic: TourTopic? {
        if case .detour(let t, _) = place { return plan.more[t] }
        return nil
    }

    /// Position among the steps being walked, for the dots. Nil on the list.
    public var progress: (index: Int, count: Int)? {
        switch place {
        case .step(let i): return (i, plan.steps.count)
        case .more: return nil
        case .detour(let t, let s): return (s, plan.more[t].steps.count)
        }
    }

    public var canGoBack: Bool {
        switch place {
        case .step(let i): return i > 0
        case .more: return !plan.steps.isEmpty
        case .detour: return true
        }
    }

    /// Going on from here ends the tour.
    public var isLast: Bool {
        switch place {
        case .step(let i): return i == plan.steps.count - 1 && plan.more.isEmpty
        case .more: return true
        case .detour: return false
        }
    }

    /// Goes on. False when that was the end.
    public mutating func next() -> Bool {
        switch place {
        case .step(let i):
            if i + 1 < plan.steps.count { place = .step(i + 1) }
            else if !plan.more.isEmpty { place = .more }
            else { return false }
        case .more:
            return false
        case .detour(let t, let s):
            place = s + 1 < plan.more[t].steps.count ? .detour(topic: t, step: s + 1) : .more
        }
        return true
    }

    public mutating func back() {
        switch place {
        case .step(let i): if i > 0 { place = .step(i - 1) }
        case .more: if !plan.steps.isEmpty { place = .step(plan.steps.count - 1) }
        case .detour(let t, let s): place = s > 0 ? .detour(topic: t, step: s - 1) : .more
        }
    }

    /// Opens a topic from the list.
    public mutating func open(topic id: String) {
        guard case .more = place, let t = plan.more.firstIndex(where: { $0.id == id }) else { return }
        place = .detour(topic: t, step: 0)
    }

    /// Back to the list, from anywhere in a topic opened from it.
    public mutating func closeDetour() {
        if case .detour = place { place = .more }
    }
}

/// What `paneler tour show` asks the app to open.
public struct TourRequest: Equatable, Sendable {
    public var mode: TourPlan.Mode
    public var topic: String?
    public init(mode: TourPlan.Mode, topic: String? = nil) {
        self.mode = mode
        self.topic = topic
    }
}
