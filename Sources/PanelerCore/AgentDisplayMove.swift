import Foundation

/// Paneler's own actions that aren't a position or a layout, each with a
/// shortcut you assign: moving the front window to the next or previous
/// display, saving the windows as a layout, keyboard hints, and the folder menu. Stored in paneler.json under
/// "shortcuts", keyed by the raw value.
public enum Action: String, CaseIterable, Codable, Sendable {
    case nextDisplay = "next-display"
    case previousDisplay = "previous-display"
    /// Opens the Save Layout window: update a layout with the windows as they
    /// are now, or save them as a new one.
    case saveLayout = "save-layout"
    /// Labels every control in the window you're using; typing a label
    /// presses it (`paneler ui hints`).
    case showHints = "show-hints"
    /// Shows your folders as a menu over an Open or Save window; picking one
    /// sends the window there (`paneler folders jump`).
    case chooseFolder = "choose-folder"

    public var name: String {
        switch self {
        case .nextDisplay: return "Move to Next Display"
        case .previousDisplay: return "Move to Previous Display"
        case .saveLayout: return "Save or Update a Layout"
        case .showHints: return "Show Keyboard Hints"
        case .chooseFolder: return "Choose a Folder"
        }
    }

    /// What `move --display` takes for this action; nil for actions that
    /// don't move a window.
    public var displayRef: String? {
        switch self {
        case .nextDisplay: return DisplayStep.next.rawValue
        case .previousDisplay: return DisplayStep.previous.rawValue
        case .saveLayout, .showHints, .chooseFolder: return nil
        }
    }

    /// The actions that move the front window to another display.
    public static var displayMoves: [Action] { allCases.filter { $0.displayRef != nil } }

    /// Hot key ids for actions start with this, so they never clash with a
    /// position id; layouts use "layout:".
    public static let hotKeyPrefix = "action:"
    public var hotKeyID: String { Action.hotKeyPrefix + rawValue }
}

/// "next" and "previous", for `move --display`.
public enum DisplayStep: String, Sendable {
    case next, previous

    var offset: Int { self == .next ? 1 : -1 }
}

extension Agent {
    // MARK: - Moving between displays

    /// The display `step` away from `current`, in reading order (left to right,
    /// then top to bottom), wrapping around at either end.
    public static func display(_ step: DisplayStep, from current: DisplayInfo, among displays: [DisplayInfo]) throws -> DisplayInfo {
        let ordered = arrangementOrder(displays)
        guard ordered.count > 1 else {
            throw PanelerError(.oneDisplay, "Only one display is connected, so there's no other display to move to.",
                             hint: "Connect another display, then press the shortcut again.")
        }
        let i = ordered.firstIndex { $0.id == current.id } ?? 0
        return ordered[(i + step.offset + ordered.count) % ordered.count]
    }

    /// Where `window` goes on `target` so it keeps its place and its share of
    /// the screen: a window on the left half of one display lands on the left
    /// half of the other. Measured in the visible areas (below the menu bar,
    /// beside the Dock), and kept inside the target's visible area.
    public static func carry(_ window: Rect, from source: DisplayInfo, to target: DisplayInfo) -> Rect {
        let s = source.visibleFrame, t = target.visibleFrame
        guard s.w > 0, s.h > 0 else { return clamp(window, to: t) }
        let sx = t.w / s.w, sy = t.h / s.h
        let r = Rect(x: t.x + (window.x - s.x) * sx, y: t.y + (window.y - s.y) * sy,
                     w: window.w * sx, h: window.h * sy)
        return clamp(r, to: t).rounded
    }

    /// `r`, no bigger than `area` and moved inside it.
    static func clamp(_ r: Rect, to area: Rect) -> Rect {
        let w = min(r.w, area.w), h = min(r.h, area.h)
        let x = min(max(r.x, area.minX), area.maxX - w)
        let y = min(max(r.y, area.minY), area.maxY - h)
        return Rect(x: x, y: y, w: w, h: h)
    }

    /// `move` with only a display: the window keeps its place and share of the
    /// screen on that display. `display` may be "next" or "previous".
    func carryWindow(_ window: WindowInfo, to ref: String, config: PanelerConfig, displays: [DisplayInfo], dryRun: Bool) throws -> Moved {
        guard let here = displayFor(window: window.frame, in: displays) else { throw PanelerError(.noDisplay, "macOS reports no displays.") }
        let target = try resolveDisplay(ref, from: here, config: config, displays: displays)
        var moved = try apply(Agent.carry(window.frame, from: here, to: target), to: window, placement: nil, dryRun: dryRun)
        moved.toDisplay = target.id
        return moved
    }

    /// A display named by id, key, main, builtin, or next/previous from `here`.
    func resolveDisplay(_ ref: String, from here: DisplayInfo, config: PanelerConfig, displays: [DisplayInfo]) throws -> DisplayInfo {
        if let step = DisplayStep(rawValue: ref) { return try Agent.display(step, from: here, among: displays) }
        return try connectedDisplay(ref, config, displays)
    }

    /// A display move's shortcut, the menu, or the Settings window.
    public func run(action: Action) throws -> Moved {
        guard let ref = action.displayRef else {
            throw PanelerError(.badInput, "\(action.name) doesn't move a window.", hint: "Press its shortcut, or run `paneler layouts save`.")
        }
        return try move(Input(["display": .string(ref)]))
    }

    // MARK: - Action shortcuts

    public struct ActionView: Encodable {
        var action: String
        var name: String
        var shortcut: String?
        var keys: String?
        init(_ action: Action, _ config: PanelerConfig) {
            self.action = action.rawValue
            name = action.name
            shortcut = config.shortcuts[action.rawValue]
            keys = shortcut.flatMap { try? Shortcut($0) }?.symbols
        }
    }

    func actionArg(_ input: Input) throws -> Action {
        let text = try input.requireString("action")
        guard let a = Action(rawValue: text) else {
            throw PanelerError(.badInput, "There's no action \"\(text)\".",
                             hint: "Use one of: \(Action.allCases.map(\.rawValue).joined(separator: ", ")). Positions and layouts have their own `shortcut set`.")
        }
        return a
    }

    func actionsList() throws -> [ActionView] {
        let config = try store.load()
        return Action.allCases.map { ActionView($0, config) }
    }

    func actionShortcutSet(_ input: Input, _ config: inout PanelerConfig) throws -> ActionView {
        let action = try actionArg(input)
        let s = try Shortcut(try input.requireString("shortcut"))
        if let other = Agent.shortcutOwner(s, in: config, except: action.hotKeyID) {
            throw PanelerError(.shortcutTaken, "\(s) is already the shortcut for \(other.name).",
                             hint: "Clear it there first with `\(other.clear)`.")
        }
        config.shortcuts[action.rawValue] = s.description
        return ActionView(action, config)
    }

    func actionShortcutClear(_ input: Input, _ config: inout PanelerConfig) throws -> ActionView {
        let action = try actionArg(input)
        config.shortcuts[action.rawValue] = nil
        return ActionView(action, config)
    }
}
