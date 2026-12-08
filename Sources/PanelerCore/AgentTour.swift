import Foundation

// `paneler tour …`: read what this Mac has seen of the tour, open it, or mark it
// seen or unseen. The app's own tour window runs the same commands, so the
// file they keep (TourSeen, in Paneler's own folder) has one writer: the agent
// queue.

extension Agent {
    static let tourCommands = ["tour.status", "tour.show", "tour.done", "tour.reset"]

    /// What this Mac has, for the steps that only apply to some Macs.
    public func tourConditions() -> Set<TourCondition> {
        let displays = (try? system.displays())?.count ?? 0
        return Set(TourCondition.allCases.filter { condition in
            switch condition {
            case .severalDisplays: displays > 1
            }
        })
    }

    func tourSeen() -> TourSeen {
        TourSeen.load(from: locations.local, welcomedBeforeTour: host.welcomedBeforeTour)
    }

    func tour(_ command: String, _ input: Input, topics: [TourTopic] = TourRegistry.topics) throws -> [String: JSONValue] {
        var seen = tourSeen()
        let met = tourConditions()

        /// The steps `step` or `topic` names; nil when it names neither.
        func named() throws -> [TourStep]? {
            let step = try input.string("step"), topic = try input.string("topic")
            if step != nil && topic != nil { throw PanelerError(.badInput, "Give --step or --topic, not both.") }
            if let step { return [try tourStep(step, topics)] }
            if let topic { return try tourTopic(topic, topics).steps }
            return nil
        }

        switch command {
        case "tour.status":
            return Agent.tourReport(seen: seen, met: met, topics: topics)
        case "tour.show":
            let request: TourRequest
            if let topic = try input.string("topic") {
                _ = try tourTopic(topic, topics)
                // A topic for something this Mac lacks has nothing to show.
                guard Tour.plan(.topic, topic: topic, seen: seen, met: met, topics: topics) != nil else {
                    return ["shown": .bool(false), "note": .string("Nothing in \(topic) applies to this Mac (tour status says which steps do).")]
                }
                request = TourRequest(mode: .topic, topic: topic)
            } else if let only = try input.string("only") {
                guard only == "new" else { throw PanelerError(.badInput, "only takes new.", hint: "Run `paneler tour new`, or `paneler tour show` for the whole tour.") }
                if Tour.news(seen: seen, met: met, topics: topics).isEmpty {
                    return ["shown": .bool(false), "note": .string(seen.welcomed ? "Nothing is new since the tour was last seen."
                                                                              : "The first run hasn't happened yet; show the whole tour instead.")]
                }
                request = TourRequest(mode: .whatsNew)
            } else {
                request = TourRequest(mode: .replay)
            }
            try host.showTour(request)
            return ["shown": .bool(true), "note": .string("Paneler opened its tour window.")]
        case "tour.done":
            if let steps = try named() { steps.forEach { seen.see($0) } } else { seen.seeAll(in: topics, met: met) }
        case "tour.reset":
            if let steps = try named() { steps.forEach { seen.forget($0) } } else { seen = TourSeen() }
        default:
            throw PanelerError(.unknownCommand, "There's no command \"\(command)\".", hint: "Run `paneler tour --help`.")
        }
        try seen.save(to: locations.local)
        host.tourChanged()
        return Agent.tourReport(seen: seen, met: met, topics: topics)
    }

    private func tourStep(_ id: String, _ topics: [TourTopic]) throws -> TourStep {
        guard let s = topics.flatMap(\.steps).first(where: { $0.id == id }) else {
            throw PanelerError(.badInput, "No step \(id). Steps: \(topics.flatMap(\.steps).map(\.id).joined(separator: ", ")).",
                             hint: "Run `paneler tour status`.")
        }
        return s
    }

    private func tourTopic(_ id: String, _ topics: [TourTopic]) throws -> TourTopic {
        guard let t = topics.first(where: { $0.id == id }) else {
            throw PanelerError(.badInput, "No topic \(id). Topics: \(topics.map(\.id).joined(separator: ", ")).",
                             hint: "Run `paneler tour status`.")
        }
        return t
    }

    /// Everything about the tour on this Mac, for `paneler tour status`: what
    /// shows next, what is new, and each step with its command, so an agent
    /// setting Paneler up can work through the same list a person sees.
    static func tourReport(seen: TourSeen, met: Set<TourCondition>, topics: [TourTopic]) -> [String: JSONValue] {
        let new = Tour.news(seen: seen, met: met, topics: topics)
        return [
            "welcomed": .bool(seen.welcomed),
            "showsNext": .string(!seen.welcomed ? "welcome" : new.isEmpty ? "nothing" : "new"),
            "new": .array(new.map { .string($0.step.id) }),
            "topics": .array(topics.map { topic in
                .object([
                    "id": .string(topic.id), "title": .string(topic.title), "tier": .string(topic.tier.rawValue),
                    "steps": .array(topic.steps.map { step in
                        var out: [String: JSONValue] = [
                            "id": .string(step.id), "title": .string(step.title), "revision": .number(Double(step.revision)),
                            "state": .string(seen.standing(of: step).rawValue),
                            "applies": .bool(step.requires.map(met.contains) ?? true),
                        ]
                        if let cli = step.cli { out["command"] = .string(cli) }
                        if let why = step.cliWhy { out["noCommand"] = .string(why) }
                        return .object(out)
                    }),
                ])
            }),
        ]
    }
}
