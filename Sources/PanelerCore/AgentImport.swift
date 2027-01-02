import Foundation

extension Agent {
    public struct ImportedPosition: Encodable {
        var position: PositionView
        /// The trigger's name or shortcut in BetterTouchTool.
        var from: String
        var notes: [String]
    }

    /// A BetterTouchTool trigger that became the shortcut of one of Paneler's
    /// own actions (Move to Next Display).
    public struct ImportedShortcut: Encodable {
        var action: String
        var shortcut: String
        var from: String
    }

    public struct Imported: Encodable {
        var imported: [ImportedPosition]
        var shortcuts: [ImportedShortcut] = []
        var skipped: [BTTImport.Skipped]
        /// Displays Paneler named on the way, so frames have a display to belong to.
        var namedDisplays: [String]
        var dryRun: Bool
    }

    /// `import.btt`: turns BetterTouchTool window actions into positions.
    /// Input: `json` (the exported triggers), `dryRun`, `replace` (overwrite
    /// positions with the same id instead of leaving them alone).
    func importBTT(_ input: Input) throws -> Imported {
        let text = try input.requireString("json")
        let dryRun = try input.bool("dryRun") ?? false
        let replace = try input.bool("replace") ?? false
        let parsed = try BTTImport.read(Data(text.utf8))
        let displays = try system.displays()
        guard !displays.isEmpty else { throw PanelerError(.noDisplay, "macOS reports no displays.") }

        var result = Imported(imported: [], skipped: parsed.skipped, namedDisplays: [], dryRun: dryRun)
        let apply = { (config: inout PanelerConfig) in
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
                            to config: inout PanelerConfig, result start: Imported) -> Imported {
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
            let label = item.name ?? item.shortcut.map { "BTT \($0)" } ?? "BetterTouchTool position \(n + 1)"
            var notes = item.notes
            if case .action(let action) = item.placement {
                result = applyImport(action, item, label: label, replace: replace, to: &config, result: result)
                continue
            }
            var position = Position(id: "", name: item.name ?? item.shortcut.map { "Position \($0)" } ?? "BetterTouchTool position \(n + 1)")

            switch item.placement {
            case .action: continue
            case .absolute(let r):
                // The display holding most of the frame, as BTT placed it.
                let overlap = { (d: DisplayInfo) in d.frame.intersection(r)?.area ?? 0 }
                guard let d = displays.max(by: { overlap($0) < overlap($1) }), overlap(d) > 0 else {
                    result.skipped.append(.init(name: label, reason: "Its frame (\(fmt(r.x.rounded(.towardZero))), \(fmt(r.y.rounded(.towardZero))), \(fmt(r.w.rounded(.towardZero)))×\(fmt(r.h.rounded(.towardZero)))) is on a display that isn't connected now. Connect it and import again."))
                    continue
                }
                let rel = r.relative(to: d.frame).rounded
                position.frames = [FrameSpec(display: key(for: d), x: rel.x, y: rel.y, w: rel.w, h: rel.h)]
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
                    position.display = key(for: found)
                }
                for d in targets {
                    let area = rel.visible ? d.visibleFrame : d.frame
                    for r in rel.frames(in: area) {
                        let f = r.relative(to: area).rounded
                        position.frames.append(FrameSpec(display: key(for: d), x: f.x, y: f.y, w: f.w, h: f.h,
                                                     area: rel.visible ? .visible : nil))
                    }
                }
                // Measured on each display, so other displays and resolutions scale.
                position.fallback = .scale
            }

            if let bad = position.frames.lazy.flatMap({ FrameCheck.problems(x: $0.x, y: $0.y, w: $0.w, h: $0.h, unit: $0.unit) }).first {
                result.skipped.append(.init(name: label, reason: "Its frame can't be used: \(bad.field): \(bad.message)"))
                continue
            }

            // An id from the name, unique in the file and in this import.
            var id = Validation.slug(from: position.name)
            if id.isEmpty || !Validation.isSlug(id) { id = "btt-\(n + 1)" }
            let isAName = config.position(id) == nil && Agent.position(called: id, in: config) != nil
            if usedIds.contains(id) || isAName {
                var k = 2
                while usedIds.contains("\(id)-\(k)") || Agent.position(called: "\(id)-\(k)", in: config) != nil { k += 1 }
                id = "\(id)-\(k)"
            }
            usedIds.insert(id)
            position.id = id
            let existing = config.positionIndex(id)
            if existing != nil && !replace {
                result.skipped.append(.init(name: label, reason: "There's already a position \"\(id)\". Run again with --replace to overwrite it."))
                continue
            }

            position.name = Agent.freeName(position.name, in: config, except: id)
            if let s = item.shortcut {
                if let shortcut = try? Shortcut(s), let other = Agent.shortcutOwner(shortcut, in: config, except: id) {
                    notes.append("\(s) is already the shortcut for \"\(other.name)\" in Paneler, so this position has no shortcut.")
                } else {
                    position.shortcut = s
                }
            } else if let problem = item.shortcutProblem {
                notes.append("Its shortcut wasn't kept: \(problem)")
            }

            if let i = existing { config.positions[i] = position } else { config.positions.append(position) }
            result.imported.append(ImportedPosition(position: PositionView(position), from: label, notes: notes))
        }
        return result
    }

    /// A trigger for one of Paneler's own actions: its key becomes that action's
    /// shortcut, unless the action has one (and not --replace) or the key is taken.
    static func applyImport(_ action: Action, _ item: BTTImport.Item, label: String, replace: Bool,
                            to config: inout PanelerConfig, result start: Imported) -> Imported {
        var result = start
        guard let s = item.shortcut else {
            let why = item.shortcutProblem.map { "Its shortcut can't be used: \($0)" }
                ?? "It has no keyboard shortcut to copy."
            result.skipped.append(.init(name: label, reason: "\(why) Set one with `paneler shortcuts set \(action.rawValue) <keys>`."))
            return result
        }
        if let current = config.shortcuts[action.rawValue], !replace {
            if (try? Shortcut(current)) != (try? Shortcut(s)) {
                result.skipped.append(.init(name: label, reason: "\(action.name) already has the shortcut \(current) in Paneler. Run again with --replace to use \(s)."))
            }
            return result
        }
        if let shortcut = try? Shortcut(s), let other = Agent.shortcutOwner(shortcut, in: config, except: action.hotKeyID) {
            result.skipped.append(.init(name: label, reason: "\(s) already opens \"\(other.name)\" in Paneler."))
            return result
        }
        config.shortcuts[action.rawValue] = s
        result.shortcuts.append(ImportedShortcut(action: action.rawValue, shortcut: s, from: label))
        return result
    }
}
