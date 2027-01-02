import Foundation

/// Ready-made positions: halves, thirds, quarters, maximize and center, as
/// percent frames for every display ("*"), measured in the visible area.
public enum Presets {
    public struct Set: Encodable, Sendable {
        public var id: String
        public var name: String
        public var summary: String
        public var positions: [Position]
    }

    static func frame(_ x: Double, _ y: Double, _ w: Double, _ h: Double, anchor: Anchor? = nil) -> FrameSpec {
        FrameSpec(display: FrameSpec.anyDisplay, x: x, y: y, w: w, h: h, area: .visible, anchor: anchor, unit: .percent)
    }

    static let third = 100.0 / 3

    public static let all: [Set] = [
        Set(id: "halves", name: "Halves", summary: "Left, right, top and bottom half. Press left or right again for two thirds, then one third.", positions: [
            Position(id: "left-half", name: "Left Half", shortcut: "ctrl+opt+left",
                     frames: [frame(0, 0, 50, 100), frame(0, 0, 2 * third, 100), frame(0, 0, third, 100)]),
            Position(id: "right-half", name: "Right Half", shortcut: "ctrl+opt+right",
                     frames: [frame(50, 0, 50, 100), frame(third, 0, 2 * third, 100), frame(2 * third, 0, third, 100)]),
            Position(id: "top-half", name: "Top Half", shortcut: "ctrl+opt+up", frames: [frame(0, 0, 100, 50)]),
            Position(id: "bottom-half", name: "Bottom Half", shortcut: "ctrl+opt+down", frames: [frame(0, 50, 100, 50)]),
        ]),
        Set(id: "maximize", name: "Maximize and center", summary: "Fill the screen, or a comfortable size in the middle.", positions: [
            Position(id: "maximize", name: "Maximize", shortcut: "ctrl+opt+return", frames: [frame(0, 0, 100, 100)]),
            Position(id: "center", name: "Center", shortcut: "ctrl+opt+c", frames: [frame(0, 0, 60, 70, anchor: .center)]),
        ]),
        Set(id: "thirds", name: "Thirds", summary: "Three columns, and two thirds on either side.", positions: [
            Position(id: "left-third", name: "Left Third", shortcut: "ctrl+opt+d", frames: [frame(0, 0, third, 100)]),
            Position(id: "center-third", name: "Center Third", shortcut: "ctrl+opt+f", frames: [frame(third, 0, third, 100)]),
            Position(id: "right-third", name: "Right Third", shortcut: "ctrl+opt+g", frames: [frame(2 * third, 0, third, 100)]),
            Position(id: "left-two-thirds", name: "Left Two Thirds", shortcut: "ctrl+opt+e", frames: [frame(0, 0, 2 * third, 100)]),
            Position(id: "right-two-thirds", name: "Right Two Thirds", shortcut: "ctrl+opt+t", frames: [frame(third, 0, 2 * third, 100)]),
        ]),
        Set(id: "quarters", name: "Quarters", summary: "The four corners of the screen.", positions: [
            Position(id: "top-left", name: "Top Left", shortcut: "ctrl+opt+u", frames: [frame(0, 0, 50, 50)]),
            Position(id: "top-right", name: "Top Right", shortcut: "ctrl+opt+i", frames: [frame(50, 0, 50, 50)]),
            Position(id: "bottom-left", name: "Bottom Left", shortcut: "ctrl+opt+j", frames: [frame(0, 50, 50, 50)]),
            Position(id: "bottom-right", name: "Bottom Right", shortcut: "ctrl+opt+k", frames: [frame(50, 50, 50, 50)]),
        ]),
    ]
}

extension Agent {
    public struct PresetSetView: Encodable {
        var id: String
        var name: String
        var summary: String
        var positions: [PositionView]
        /// How many of its positions paneler.json already has.
        var added: Int
    }

    func presetsList() throws -> [PresetSetView] {
        let config = try store.load()
        return Presets.all.map { set in
            PresetSetView(id: set.id, name: set.name, summary: set.summary, positions: set.positions.map(PositionView.init),
                          added: set.positions.filter { config.position($0.id) != nil }.count)
        }
    }

    public struct PresetsAdded: Encodable {
        var added: [PositionView]
        /// Positions left out (already there), each with why.
        var skipped: [Skipped]
        /// Added without its shortcut, because a position, layout or action has it.
        var notes: [String]
        struct Skipped: Encodable { var id: String; var reason: String }
    }

    /// `positions.presets.add`: `sets`, a list of set ids ("halves", …).
    func presetsAdd(_ input: Input, _ config: inout PanelerConfig) throws -> PresetsAdded {
        let ids = try input.stringList("sets")
        guard !ids.isEmpty else {
            throw PanelerError(.badInput, "Say which sets to add.", hint: "Run `paneler positions presets list` for their names.")
        }
        var result = PresetsAdded(added: [], skipped: [], notes: [])
        for id in ids {
            guard let set = Presets.all.first(where: { $0.id == id }) else {
                throw PanelerError(.badInput, "There's no ready-made set \"\(id)\".",
                                 hint: "Pick from \(Presets.all.map(\.id).joined(separator: ", ")).")
            }
            for var p in set.positions {
                if config.position(p.id) != nil {
                    result.skipped.append(.init(id: p.id, reason: "There's already a position \"\(p.id)\"."))
                    continue
                }
                if let other = Agent.position(called: p.id, in: config) {
                    result.skipped.append(.init(id: p.id, reason: "The position \(other.id) is already named \"\(other.name)\"."))
                    continue
                }
                p.name = Agent.freeName(p.name, in: config)
                if let text = p.shortcut, let s = try? Shortcut(text), let other = Agent.shortcutOwner(s, in: config) {
                    result.notes.append("\(p.name) has no shortcut: \(s) is already the shortcut for \(other.name).")
                    p.shortcut = nil
                }
                config.positions.append(p)
                result.added.append(PositionView(p))
            }
        }
        return result
    }
}
