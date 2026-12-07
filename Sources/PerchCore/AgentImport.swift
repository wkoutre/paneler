import Foundation

extension Agent {
    public struct ImportedSpot: Encodable {
        var spot: SpotView
        /// The trigger's name or shortcut in BetterTouchTool.
        var from: String
        var notes: [String]
    }

    public struct Imported: Encodable {
        var imported: [ImportedSpot]
        var skipped: [BTTImport.Skipped]
        /// Displays Perch named on the way, so frames have a display to belong to.
        var namedDisplays: [String]
        var dryRun: Bool
    }

    /// `import.btt`: turns BetterTouchTool window actions into spots.
    /// Input: `json` (the exported triggers), `dryRun`, `replace` (overwrite
    /// spots with the same id instead of leaving them alone).
    func importBTT(_ input: Input) throws -> Imported {
        let text = try input.requireString("json")
        let dryRun = try input.bool("dryRun") ?? false
        let replace = try input.bool("replace") ?? false
        let parsed = try BTTImport.read(Data(text.utf8))
        let displays = try system.displays()
        guard !displays.isEmpty else { throw PerchError(.noDisplay, "macOS reports no displays.") }

        var result = Imported(imported: [], skipped: parsed.skipped, namedDisplays: [], dryRun: dryRun)
        let apply = { (config: inout PerchConfig) in
            result = Agent.applyImport(parsed, displays: displays, replace: replace, to: &config, result: result)
        }
        if dryRun {
            var copy = try store.load()
            apply(&copy)
        } else {
            try changing { apply(&$0) }
        }
        return result
    }

    static func applyImport(_ parsed: BTTImport.Result, displays: [DisplayInfo], replace: Bool,
                            to config: inout PerchConfig, result start: Imported) -> Imported {
        var result = start
        var assigned = DisplayMatcher.assign(config.displays, to: displays)
        func key(for d: DisplayInfo) -> String {
            if let k = assigned[d.id] { return k }
            let k = Agent.suggestedKey(for: d, in: config)
            config.displays[k] = DisplayEntry(title: d.name.isEmpty ? nil : d.name,
                                              match: DisplayMatcher.fingerprint(of: d, among: displays), lastSize: d.size)
            assigned[d.id] = k
            result.namedDisplays.append(k)
            return k
        }
        var usedIds = Set<String>()
        for (n, item) in parsed.items.enumerated() {
            let label = item.name ?? item.shortcut.map { "BTT \($0)" } ?? "BetterTouchTool spot \(n + 1)"
            var notes = item.notes
            var spot = Spot(id: "", name: item.name ?? item.shortcut.map { "Spot \($0)" } ?? "BetterTouchTool spot \(n + 1)")

            switch item.placement {
            case .absolute(let r):
                // The display holding most of the frame, as BTT placed it.
                let overlap = { (d: DisplayInfo) in d.frame.intersection(r)?.area ?? 0 }
                guard let d = displays.max(by: { overlap($0) < overlap($1) }), overlap(d) > 0 else {
                    result.skipped.append(.init(name: label, reason: "Its frame (\(Int(r.x)), \(Int(r.y)), \(Int(r.w))×\(Int(r.h))) is on a display that isn't connected now. Connect it and import again."))
                    continue
                }
                let rel = r.relative(to: d.frame).rounded
                spot.frames = [FrameSpec(display: key(for: d), x: rel.x, y: rel.y, w: rel.w, h: rel.h)]
            case .relative(let rel):
                var targets = displays
                if let pin = rel.pin {
                    let found: DisplayInfo?
                    switch pin {
                    case .main: found = displays.first { $0.main }
                    case .builtin: found = displays.first { $0.builtin }
                    case .uuid(let u): found = displays.first { $0.uuid?.caseInsensitiveCompare(u) == .orderedSame }
                    }
                    guard let found else {
                        result.skipped.append(.init(name: label, reason: "It always uses a display that isn't connected now."))
                        continue
                    }
                    targets = [found]
                    spot.display = key(for: found)
                }
                for d in targets {
                    let area = rel.visible ? d.visibleFrame : d.frame
                    for r in rel.frames(in: area) {
                        let f = r.relative(to: area).rounded
                        spot.frames.append(FrameSpec(display: key(for: d), x: f.x, y: f.y, w: f.w, h: f.h,
                                                     area: rel.visible ? .visible : nil))
                    }
                }
                // Measured on each display, so other displays and resolutions scale.
                spot.fallback = .scale
            }

            // An id from the name, unique in the file and in this import.
            var id = Validation.slug(from: spot.name)
            if id.isEmpty || !Validation.isSlug(id) { id = "btt-\(n + 1)" }
            if usedIds.contains(id) {
                var k = 2
                while usedIds.contains("\(id)-\(k)") || (config.spot("\(id)-\(k)") != nil) { k += 1 }
                id = "\(id)-\(k)"
            }
            usedIds.insert(id)
            spot.id = id
            let existing = config.spotIndex(id)
            if existing != nil && !replace {
                result.skipped.append(.init(name: label, reason: "There's already a spot \"\(id)\". Run again with --replace to overwrite it."))
                continue
            }

            if let s = item.shortcut {
                if let other = config.spots.first(where: { $0.id != id && $0.shortcut.flatMap { try? Shortcut($0) } == (try? Shortcut(s)) }) {
                    notes.append("\(s) already opens \"\(other.name)\" in Perch, so this spot has no shortcut.")
                } else if let taken = result.imported.first(where: { $0.spot.shortcut == s }) {
                    notes.append("\(s) is also on \"\(taken.spot.name)\" in BetterTouchTool; Perch kept it there.")
                } else {
                    spot.shortcut = s
                }
            } else if let problem = item.shortcutProblem {
                notes.append("Its shortcut wasn't kept: \(problem)")
            }

            if let i = existing { config.spots[i] = spot } else { config.spots.append(spot) }
            result.imported.append(ImportedSpot(spot: SpotView(spot), from: label, notes: notes))
        }
        return result
    }
}
