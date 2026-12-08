import AppKit
import Combine
import PanelerCore
import SwiftUI

/// The tour in the app (docs/tour.md): the first run, What's New and the
/// replay, all drawn by TourView from the same steps. PanelerCore's Tour decides
/// which steps; this holds the one being shown and what this Mac has seen.
/// Every change to what was seen is a `paneler tour` command on the agent queue,
/// so the window and the CLI keep one file with one writer.
@MainActor
final class TourModel: ObservableObject {
    private let model: Model
    /// This Mac finished the welcome Paneler had before the tour.
    private let welcomedBeforeTour: Bool
    /// The tour on screen, or nil.
    @Published private(set) var session: TourSession?
    @Published private(set) var seen: TourSeen
    @Published private(set) var met: Set<TourCondition>
    /// The topics opened from the list of further topics, this showing.
    @Published private(set) var opened: Set<String> = []
    /// Whether the last move went forward, so a step comes in from that side.
    private(set) var movedForward = true
    /// Ends the window when the tour ends.
    var onEnd: ((TourPlan.Mode) -> Void)?
    private var displays: AnyCancellable?

    init(model: Model, welcomedBeforeTour: Bool) {
        self.model = model
        self.welcomedBeforeTour = welcomedBeforeTour
        seen = TourSeen.load(from: model.agent.locations.local, welcomedBeforeTour: welcomedBeforeTour)
        met = TourModel.conditions(screens: model.screens)
        // A second display connecting brings its steps into What's New.
        displays = model.$screens.sink { [weak self] screens in
            guard let self else { return }
            let now = TourModel.conditions(screens: screens)
            if now != self.met { self.met = now }
        }
    }

    /// The same conditions as Agent.tourConditions, from what the app shows.
    static func conditions(screens: [DisplayInfo]) -> Set<TourCondition> {
        Set(TourCondition.allCases.filter { condition in
            switch condition {
            case .severalDisplays: screens.count > 1
            }
        })
    }

    /// What's New: steps added or changed since the tour was last seen. The
    /// menu and Settings offer these; they never open by themselves.
    var news: [TourPlan.Entry] { Tour.news(seen: seen, met: met) }

    /// A `paneler tour` command changed what was seen.
    func reload() {
        let saved = TourSeen.load(from: model.agent.locations.local, welcomedBeforeTour: welcomedBeforeTour)
        if saved != seen { seen = saved }
    }

    /// Starts a showing. False when there is nothing to show.
    @discardableResult
    func start(_ mode: TourPlan.Mode, topic: String? = nil) -> Bool {
        guard let plan = Tour.plan(mode, topic: topic, seen: seen, met: met), let session = TourSession(plan) else { return false }
        opened = []
        movedForward = true
        self.session = session
        markSeen()
        return true
    }

    func next() {
        guard var s = session else { return }
        movedForward = true
        if s.next() {
            session = s
            markSeen()
        } else {
            finish()
        }
    }

    func back() {
        guard var s = session else { return }
        movedForward = false
        s.back()
        session = s
    }

    /// Opens a topic from the list of further topics.
    func open(topic id: String) {
        guard var s = session else { return }
        movedForward = true
        s.open(topic: id)
        opened.insert(id)
        session = s
        markSeen()
    }

    /// Done, Skip, Close or the window's close button. Either way the tour is
    /// over and What's New starts from today: everything there is now counts
    /// as seen. One topic opened by itself only closes.
    func finish() {
        guard let s = session else { return }
        if s.plan.mode != .topic { catchUp() }
        session = nil
        onEnd?(s.plan.mode)
    }

    /// Dismisses What's New without showing it: `paneler tour done`.
    func catchUp() {
        seen.seeAll(in: TourRegistry.topics, met: met)
        model.run("tour.done", reload: false, showsErrors: false) { [weak self] _ in self?.reload() }
    }

    /// A step counts as seen once it has been on screen: `paneler tour done --step`.
    private func markSeen() {
        guard let step = session?.entry?.step, seen.standing(of: step) != .seen else { return }
        seen.see(step)
        model.run("tour.done", ["step": .string(step.id)], reload: false, showsErrors: false)
    }
}
