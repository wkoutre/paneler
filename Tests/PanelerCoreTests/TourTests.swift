import Foundation
import Testing
@testable import PanelerCore

/// A host that records what the tour asked of the app.
final class TourHost: AgentHost, @unchecked Sendable {
    var shown: [TourRequest] = []
    var changes = 0
    var welcomedBeforeTour = false
    var version: String { "test" }
    func shortcutProblems() -> [String: String] { [:] }
    func preview(_ placement: Placement) throws {}
    func configChanged() {}
    func openAtLogin(_ set: Bool?) throws -> Bool { false }
    func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
    func showTour(_ request: TourRequest) throws { shown.append(request) }
    func tourChanged() { changes += 1 }
}

@Suite struct TourTests {
    private func step(_ id: String, revision: Int = 1, changed: String? = nil, requires: TourCondition? = nil,
                      cli: String? = nil, cliWhy: String? = nil) -> TourStep {
        TourStep(id: id, revision: revision, title: "Title of \(id)", body: "Body.", changed: changed, symbol: "star",
                 requires: requires, cli: cli, cliWhy: cliWhy)
    }

    private func topic(_ id: String, _ tier: TourTopic.Tier, _ steps: [TourStep]) -> TourTopic {
        TourTopic(id: id, title: id.capitalized, summary: "Summary.", symbol: "star", tile: .tileSky, tier: tier, page: nil, steps: steps)
    }

    /// Two essential steps, then a topic of two and a topic only for Macs with two displays.
    private var sample: [TourTopic] {
        [topic("start", .essential, [step("a"), step("b")]),
         topic("extra", .more, [step("c"), step("d")]),
         topic("two", .more, [step("e", requires: .severalDisplays)])]
    }

    private func tourAgent(displays: Int = 1, welcomedBeforeTour: Bool = false) -> (Agent, TourHost, URL) {
        let home = tempHome()
        let sys = FakeSystem()
        sys.screens = Array(sys.screens.prefix(displays))
        let host = TourHost()
        host.welcomedBeforeTour = welcomedBeforeTour
        let a = Agent(system: sys, locations: Locations.resolve(environment: ["PANELER_HOME": home.path]), host: host)
        return (a, host, home)
    }

    private func run(_ a: Agent, _ command: String, _ input: [String: JSONValue] = [:]) throws -> [String: JSONValue] {
        try a.tour(command, Input(input), topics: sample)
    }

    private func ids(_ v: JSONValue?) -> [String] {
        guard case .array(let a)? = v else { return [] }
        return a.compactMap { if case .string(let s) = $0 { s } else { nil } }
    }

    // MARK: Which steps show

    @Test func theFirstRunWalksTheEssentialsThenOffersTheRest() throws {
        let plan = try #require(Tour.plan(.welcome, seen: TourSeen(), met: [], topics: sample))
        #expect(plan.steps.map(\.id) == ["a", "b"])
        #expect(plan.steps.allSatisfy { $0.note == nil })
        // The two-display topic isn't offered with one display.
        #expect(plan.more.map(\.id) == ["extra"])
        let two = try #require(Tour.plan(.welcome, seen: TourSeen(), met: [.severalDisplays], topics: sample))
        #expect(two.more.map(\.id) == ["extra", "two"])
    }

    @Test func onlyTheFirstRunShowsByItself() {
        #expect(Tour.modeAtLaunch(seen: TourSeen()) == .welcome)
        var seen = TourSeen()
        seen.seeAll(in: sample, met: [.severalDisplays])
        #expect(Tour.modeAtLaunch(seen: seen) == nil)
        // Something new is offered in the menu and Settings, never opened by itself.
        seen.forget(sample[0].steps[0])
        #expect(Tour.modeAtLaunch(seen: seen) == nil)
        #expect(Tour.news(seen: seen, met: [], topics: sample).map(\.id) == ["a"])
        // The development aid.
        #expect(Tour.modeAtLaunch(seen: TourSeen(), override: "off") == nil)
        #expect(Tour.modeAtLaunch(seen: seen, override: "welcome") == .welcome)
        #expect(Tour.modeAtLaunch(seen: seen, override: "new") == .whatsNew)
    }

    @Test func whatsNewIsEmptyUntilTheFirstRunIsOver() {
        #expect(Tour.news(seen: TourSeen(), met: [], topics: sample).isEmpty)
        #expect(Tour.plan(.whatsNew, seen: TourSeen(), met: [], topics: sample) == nil)
    }

    @Test func finishingCatchesUpSoOnlyLaterStepsAreNew() throws {
        var seen = TourSeen()
        seen.seeAll(in: sample, met: [.severalDisplays])
        #expect(seen.welcomed)
        #expect(Tour.news(seen: seen, met: [.severalDisplays], topics: sample).isEmpty)

        // The next release adds a step and changes one.
        let next = [topic("start", .essential, [step("a", revision: 2, changed: "Now also does this."), step("b")]),
                    topic("extra", .more, [step("c"), step("d"), step("f")]),
                    topic("two", .more, [step("e", requires: .severalDisplays)])]
        let plan = try #require(Tour.plan(.whatsNew, seen: seen, met: [], topics: next))
        #expect(plan.steps.map(\.id) == ["a", "f"])
        #expect(plan.steps[0].note == .updated("Now also does this."))
        #expect(plan.steps[1].note == .new)
        #expect(plan.more.isEmpty)

        for entry in plan.steps { seen.see(entry.step) }
        #expect(Tour.plan(.whatsNew, seen: seen, met: [], topics: next) == nil)
    }

    /// Finishing the tour with one display leaves the two-display step unseen:
    /// it is offered the day a second display is connected.
    @Test func aStepForSomethingThisMacLacksWaitsUntilItApplies() {
        var seen = TourSeen()
        seen.seeAll(in: sample, met: [])
        #expect(seen.steps["e"] == nil)
        #expect(Tour.news(seen: seen, met: [], topics: sample).isEmpty)
        #expect(Tour.news(seen: seen, met: [.severalDisplays], topics: sample).map(\.id) == ["e"])
    }

    @Test func seeingAnOlderRevisionNeverLowersWhatWasSeen() {
        var seen = TourSeen(steps: ["a": 3])
        seen.see(step("a", revision: 2))
        #expect(seen.steps["a"] == 3)
        #expect(seen.standing(of: step("a", revision: 3)) == .seen)
        #expect(seen.standing(of: step("a", revision: 4)) == .updated)
        #expect(seen.standing(of: step("z")) == .new)
    }

    @Test func oneTopicShowsOnlyItsStepsThatApply() throws {
        let plan = try #require(Tour.plan(.topic, topic: "extra", seen: TourSeen(), met: [], topics: sample))
        #expect(plan.steps.map(\.id) == ["c", "d"])
        #expect(Tour.plan(.topic, topic: "two", seen: TourSeen(), met: [], topics: sample) == nil)
        #expect(Tour.plan(.topic, topic: "nope", seen: TourSeen(), met: [], topics: sample) == nil)
    }

    // MARK: Going through a plan

    @Test func forwardThroughTheStepsThenTheListThenATopicAndBack() throws {
        let plan = try #require(Tour.plan(.welcome, seen: TourSeen(), met: [], topics: sample))
        var s = try #require(TourSession(plan))
        #expect(s.entry?.id == "a")
        #expect(!s.canGoBack)
        #expect(!s.isLast)
        #expect(s.progress?.index == 0)
        #expect(s.progress?.count == 2)
        do { let went = s.next(); #expect(went) }
        #expect(s.entry?.id == "b")
        do { let went = s.next(); #expect(went) }
        #expect(s.place == .more)
        #expect(s.entry == nil)
        #expect(s.isLast)
        s.open(topic: "extra")
        #expect(s.entry?.id == "c")
        #expect(s.detourTopic?.id == "extra")
        do { let went = s.next(); #expect(went) }
        #expect(s.entry?.id == "d")
        s.back()
        #expect(s.entry?.id == "c")
        s.back()
        #expect(s.place == .more)
        s.open(topic: "extra")
        do { let went = s.next(); #expect(went) }
        do { let went = s.next(); #expect(went) }
        // A topic ends back at the list, not at the end of the tour.
        #expect(s.place == .more)
        s.back()
        #expect(s.entry?.id == "b")
        do { let went = s.next(); #expect(went) }
        do { let went = s.next(); #expect(!went) }
    }

    @Test func whatsNewEndsAfterItsLastStep() throws {
        var seen = TourSeen()
        seen.seeAll(in: [sample[0]], met: [])
        let plan = try #require(Tour.plan(.whatsNew, seen: seen, met: [], topics: sample))
        var s = try #require(TourSession(plan))
        #expect(s.entry?.id == "c")
        do { let went = s.next(); #expect(went) }
        #expect(s.isLast)
        do { let went = s.next(); #expect(!went) }
        #expect(s.entry?.id == "d")
    }

    @Test func openingATopicThatIsNotOfferedDoesNothing() throws {
        let plan = try #require(Tour.plan(.welcome, seen: TourSeen(), met: [], topics: sample))
        var s = try #require(TourSession(plan))
        s.open(topic: "extra")  // not at the list yet
        #expect(s.entry?.id == "a")
        _ = s.next(); _ = s.next()
        s.open(topic: "two")  // not offered with one display
        #expect(s.place == .more)
        s.closeDetour()
        #expect(s.place == .more)
    }

    // MARK: Remembering

    @Test func whatWasSeenIsKeptInPanelersOwnFolder() throws {
        let home = tempHome()
        #expect(TourSeen.load(from: home) == TourSeen())
        var seen = TourSeen()
        seen.see(step("a", revision: 2))
        seen.welcomed = true
        try seen.save(to: home)
        #expect(TourSeen.load(from: home) == TourSeen(steps: ["a": 2], welcomed: true))
        let attrs = try FileManager.default.attributesOfItem(atPath: home.appendingPathComponent(TourSeen.fileName).path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
        // Anything that isn't a revision is dropped, not trusted.
        try Data(#"{"steps": {"a": 2, "b": "yes", "c": 0, "d": -1, "e": true}, "welcomed": true}"#.utf8)
            .write(to: home.appendingPathComponent(TourSeen.fileName))
        #expect(TourSeen.load(from: home).steps == ["a": 2])
        try Data("not json".utf8).write(to: home.appendingPathComponent(TourSeen.fileName))
        #expect(TourSeen.load(from: home) == TourSeen())
    }

    /// A Mac that went through the welcome Paneler had before the tour starts
    /// from what that welcome showed: its first What's New is only what came
    /// after, and the step that changed shows as updated.
    @Test func aMacThatSawTheOldWelcomeGetsOnlyWhatCameAfter() throws {
        let home = tempHome()
        let before = ["a": 1, "b": 1, "c": 1]
        let seen = TourSeen.load(from: home, welcomedBeforeTour: true, before: before)
        #expect(seen.welcomed)
        let next = [topic("start", .essential, [step("a", revision: 2, changed: "A new look."), step("b")]),
                    topic("extra", .more, [step("c"), step("d")])]
        let news = Tour.news(seen: seen, met: [], topics: next)
        #expect(news.map(\.id) == ["a", "d"])
        #expect(news[0].note == .updated("A new look."))
        // Once the file exists, it is what counts.
        try TourSeen(welcomed: true).save(to: home)
        #expect(TourSeen.load(from: home, welcomedBeforeTour: true, before: before) == TourSeen(welcomed: true))
        // A new Mac has seen nothing.
        #expect(TourSeen.load(from: tempHome(), welcomedBeforeTour: false, before: before) == TourSeen())
    }

    /// The real list: what a Mac that finished the old welcome is offered
    /// after updating to the Paneler with the tour.
    @Test func updatingFromTheOldWelcomeOffersTodaysFeatures() {
        let seen = TourSeen.load(from: tempHome(), welcomedBeforeTour: true)
        let news = Tour.news(seen: seen, met: [.severalDisplays])
        #expect(news.map(\.id) == ["welcome", "open-at-login", "agent", "skill", "save-layout", "display-moves", "drop-zones", "restore-on-drag", "snap-animation", "text-size", "hints", "agent-controls", "folder-jump", "auto-update", "changelog"])
        #expect(news.first?.note == .updated(TourRegistry.topics[0].steps[0].changed))
        // One display: the display moves wait for a second one.
        #expect(!Tour.news(seen: seen, met: []).map(\.id).contains("display-moves"))
    }

    @Test func theRealTourIsWellFormed() {
        let steps = TourRegistry.topics.flatMap(\.steps)
        #expect(Set(steps.map(\.id)).count == steps.count)
        #expect(TourRegistry.topics.filter { $0.tier == .essential }.flatMap(\.steps).count <= 6)
        for s in steps where s.control != nil { #expect(s.cli != nil || s.cliWhy != nil, "\(s.id)") }
        for s in steps { if let cli = s.cli { #expect(cli.hasPrefix("paneler "), "\(s.id)") } }
        for id in TourRegistry.seenBeforeTour.keys { #expect(steps.contains { $0.id == id }, "\(id)") }
    }

    // MARK: paneler tour

    @Test func statusSaysWhatShowsNextAndEachStepsCommand() throws {
        let (a, host, home) = tourAgent()
        let topics = [topic("start", .essential, [
            step("a", cli: "paneler login set on"),
            step("e", requires: .severalDisplays, cliWhy: "Only macOS can."),
        ])]
        let status = try a.tour("tour.status", Input(), topics: topics)
        #expect(status["welcomed"] == .bool(false))
        #expect(status["showsNext"] == .string("welcome"))
        guard case .array(let ts)? = status["topics"], case .object(let t) = ts[0], case .array(let ss)? = t["steps"],
              case .object(let s0) = ss[0], case .object(let s1) = ss[1] else { Issue.record("shape"); return }
        #expect(s0["state"] == .string("new"))
        #expect(s0["command"] == .string("paneler login set on"))
        #expect(s0["applies"] == .bool(true))
        #expect(s1["noCommand"] == .string("Only macOS can."))
        #expect(s1["applies"] == .bool(false))
        // Reading changes nothing.
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(TourSeen.fileName).path))
        #expect(host.changes == 0)
    }

    @Test func doneAndResetMarkAllOfItOneTopicOrOneStep() throws {
        let (a, host, home) = tourAgent()
        var out = try run(a, "tour.done")
        #expect(out["welcomed"] == .bool(true))
        #expect(out["showsNext"] == .string("nothing"))
        // The two-display step doesn't apply here, so it is left for the day it does.
        #expect(TourSeen.load(from: home).steps.count == 4)
        #expect(host.changes == 1)

        out = try run(a, "tour.reset", ["step": .string("c")])
        #expect(ids(out["new"]) == ["c"])
        #expect(out["showsNext"] == .string("new"))
        out = try run(a, "tour.reset", ["topic": .string("start")])
        #expect(ids(out["new"]) == ["a", "b", "c"])
        out = try run(a, "tour.done", ["topic": .string("start")])
        #expect(ids(out["new"]) == ["c"])
        out = try run(a, "tour.done", ["step": .string("c")])
        #expect(ids(out["new"]) == [])

        out = try run(a, "tour.reset")
        #expect(out["showsNext"] == .string("welcome"))
        #expect(TourSeen.load(from: home) == TourSeen())
    }

    @Test func aWrongNameIsRefusedAndChangesNothing() {
        let (a, host, home) = tourAgent()
        func refusal(_ command: String, _ input: [String: JSONValue]) -> String? {
            do { _ = try run(a, command, input); return nil } catch let e as PanelerError { return e.message } catch { return "\(error)" }
        }
        #expect(refusal("tour.done", ["step": .string("nope")]) == "No step nope. Steps: a, b, c, d, e.")
        #expect(refusal("tour.reset", ["topic": .string("nope")]) == "No topic nope. Topics: start, extra, two.")
        #expect(refusal("tour.done", ["step": .string("a"), "topic": .string("start")]) == "Give --step or --topic, not both.")
        #expect(refusal("tour.show", ["topic": .string("nope")]) == "No topic nope. Topics: start, extra, two.")
        #expect(refusal("tour.show", ["only": .string("old")]) != nil)
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(TourSeen.fileName).path))
        #expect(host.shown.isEmpty)
    }

    @Test func showAsksTheAppToOpenTheTour() throws {
        let (a, host, _) = tourAgent()
        var out = try run(a, "tour.show")
        #expect(out["shown"] == .bool(true))
        #expect(host.shown == [TourRequest(mode: .replay)])
        _ = try run(a, "tour.show", ["topic": .string("extra")])
        #expect(host.shown.last == TourRequest(mode: .topic, topic: "extra"))
        // A topic that doesn't apply here opens nothing, and says why.
        out = try run(a, "tour.show", ["topic": .string("two")])
        #expect(out["shown"] == .bool(false))
        // What's New with nothing new opens nothing.
        out = try run(a, "tour.show", ["only": .string("new")])
        #expect(out["shown"] == .bool(false))
        _ = try run(a, "tour.done")
        _ = try run(a, "tour.reset", ["step": .string("d")])
        out = try run(a, "tour.show", ["only": .string("new")])
        #expect(out["shown"] == .bool(true))
        #expect(host.shown.last == TourRequest(mode: .whatsNew))
        #expect(host.shown.count == 3)
    }

    @Test func theTourCommandsGoThroughTheEnvelope() {
        let (a, _, _) = tourAgent(displays: 2)
        let status = call(a, "tour.status")
        #expect(status["ok"] as? Bool == true)
        let steps = ((status["data"] as? [String: Any])?["topics"] as? [[String: Any]])?.flatMap { $0["steps"] as? [[String: Any]] ?? [] } ?? []
        #expect(steps.first { $0["id"] as? String == "display-moves" }?["applies"] as? Bool == true)
        // Without the app there is no window to show it in.
        let none = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]))
        let shown = call(none, "tour.show")
        #expect((shown["error"] as? [String: Any])?["code"] as? String == "NOT_AVAILABLE")
    }
}
