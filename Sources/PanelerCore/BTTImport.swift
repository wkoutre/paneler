import Foundation

/// Reads BetterTouchTool triggers (an exported .bttpreset, or the JSON that
/// `tell application "BetterTouchTool" to get_triggers` returns) and finds the
/// window placements Paneler can take over, with their keyboard shortcuts.
///
/// Pure: it turns JSON into `Item`s. Agent's `import.btt` decides displays,
/// position ids and what to keep. Field names and action numbers follow BTT's
/// action and trigger JSON reference (docs.folivora.ai).
public enum BTTImport {
    /// One BTT trigger that places a window.
    public struct Item: Equatable, Sendable {
        /// The trigger's own name in BTT, else the action's, else nil.
        public var name: String?
        /// Paneler's text for the trigger's key, when it has one Paneler can use.
        public var shortcut: String?
        /// Why the trigger's key isn't kept, when it has one.
        public var shortcutProblem: String?
        public var placement: Placement
        /// What Paneler did differently from BTT, said once per item.
        public var notes: [String]
    }

    public enum Placement: Equatable, Sendable {
        /// "Move Window to Specific Size and Position": one rectangle in
        /// global top-left points.
        case absolute(Rect)
        /// A placement measured on whatever display the window is on (or the
        /// pinned one): halves, thirds, custom anchors, grid cells.
        case relative(Relative)
        /// "Move Window to Next Monitor": Paneler's next-display action.
        case action(Action)
    }

    /// Where a relative placement lands, given a display's areas. More than one
    /// rectangle means BTT cycles through them on repeated presses.
    public struct Relative: Equatable, Sendable {
        public var pin: Pin?
        /// Measured in the visible area (below the menu bar, beside the Dock).
        public var visible: Bool
        public var steps: [Step]
        /// Applied after placement, in points (0 = none).
        public var minW = 0.0, maxW = 0.0, minH = 0.0, maxH = 0.0
        public var constrain = false

        public func frames(in area: Rect) -> [Rect] {
            steps.map { step in
                var r = step.rect(in: area)
                r = limit(r, step.anchor)
                if constrain { r = Relative.clamp(r, to: area) }
                return r
            }
        }

        func limit(_ r: Rect, _ anchor: Corner) -> Rect {
            var w = r.w, h = r.h
            if minW > 0 { w = max(w, minW) }
            if maxW > 0 { w = min(w, maxW) }
            if minH > 0 { h = max(h, minH) }
            if maxH > 0 { h = min(h, maxH) }
            if w == r.w && h == r.h { return r }
            let p = anchor.point(of: r)
            return anchor.rect(placing: p, w: w, h: h)
        }

        static func clamp(_ r: Rect, to a: Rect) -> Rect {
            let w = min(r.w, a.w), h = min(r.h, a.h)
            let x = min(max(r.x, a.minX), a.maxX - w)
            let y = min(max(r.y, a.minY), a.maxY - h)
            return Rect(x: x, y: y, w: w, h: h)
        }
    }

    public enum Pin: Equatable, Sendable {
        case main
        case builtin
        case uuid(String)
    }

    /// One placement inside a display's area.
    public enum Step: Equatable, Sendable {
        /// Fractions of the area (0...1).
        case fraction(x: Double, y: Double, w: Double, h: Double)
        /// BTT's "custom position and size" form: a window point put on an
        /// area point plus an offset, with a size.
        case anchored(Anchored)
        /// A cell of an even grid with gaps between cells, 1-based.
        case grid(Grid)

        var anchor: Corner {
            if case .anchored(let a) = self { return a.windowPoint }
            return .topLeft
        }

        func rect(in area: Rect) -> Rect {
            switch self {
            case let .fraction(x, y, w, h):
                return Rect(x: area.x + x * area.w, y: area.y + y * area.h, w: w * area.w, h: h * area.h)
            case .anchored(let a):
                return a.rect(in: area)
            case .grid(let g):
                return g.rect(in: area)
            }
        }
    }

    public struct Grid: Equatable, Sendable {
        public var col, lastCol, cols, row, lastRow, rows: Int
        public var gap: Double

        func rect(in area: Rect) -> Rect {
            func axis(_ start: Double, _ span: Double, _ first: Int, _ last: Int, _ count: Int) -> (Double, Double) {
                let cell = (span - gap * Double(count - 1)) / Double(count)
                let origin = start + Double(first - 1) * (cell + gap)
                let n = Double(last - first + 1)
                return (origin, n * cell + (n - 1) * gap)
            }
            let x = axis(area.x, area.w, col, lastCol, cols)
            let y = axis(area.y, area.h, row, lastRow, rows)
            return Rect(x: x.0, y: y.0, w: x.1, h: y.1)
        }
    }

    public struct Anchored: Equatable, Sendable {
        public enum Length: Equatable, Sendable {
            case points(Double)
            /// Percent of the area, plus points.
            case percent(Double, plus: Double)
            /// From the placed edge to the far edge of the area.
            case fill
        }

        public enum Offset: Equatable, Sendable {
            case points(Double)
            case percentOfArea(Double)
            case percentOfWindow(Double)
        }

        public var windowPoint: Corner
        public var areaPoint: Corner
        public var dx: Offset
        /// Positive = down (Paneler's direction; BTT stores up).
        public var dy: Offset
        public var w: Length
        public var h: Length
        /// Inset of the area before placing, in points or percent of its smaller side.
        public var margin: Double = 0
        public var marginPercent = false

        func rect(in full: Rect) -> Rect {
            var area = full
            let m = marginPercent ? min(full.w, full.h) * margin / 100 : margin
            if m > 0 { area = Rect(x: full.x + m, y: full.y + m, w: full.w - 2 * m, h: full.h - 2 * m) }
            func length(_ l: Length, _ span: Double) -> Double? {
                switch l {
                case .points(let v): return v
                case let .percent(p, plus): return span * p / 100 + plus
                case .fill: return nil
                }
            }
            let fixedW = length(w, area.w), fixedH = length(h, area.h)
            // A filled side takes its size from where the window lands, so place
            // with a zero size first and grow toward the area's far edge.
            let target = areaPoint.point(of: area)
            func offset(_ o: Offset, _ span: Double, _ window: Double) -> Double {
                switch o {
                case .points(let v): return v
                case .percentOfArea(let p): return span * p / 100
                case .percentOfWindow(let p): return window * p / 100
                }
            }
            let ww = fixedW ?? 0, wh = fixedH ?? 0
            let p = (x: target.x + offset(dx, area.w, ww), y: target.y + offset(dy, area.h, wh))
            var r = windowPoint.rect(placing: p, w: ww, h: wh)
            if fixedW == nil {
                // Fill toward whichever side the window's placed point leaves open.
                if windowPoint.isRight { r = Rect(x: area.minX, y: r.y, w: r.maxX - area.minX, h: r.h) }
                else { r = Rect(x: r.x, y: r.y, w: area.maxX - r.x, h: r.h) }
            }
            if fixedH == nil {
                if windowPoint.isBottom { r = Rect(x: r.x, y: area.minY, w: r.w, h: r.maxY - area.minY) }
                else { r = Rect(x: r.x, y: r.y, w: r.w, h: area.maxY - r.y) }
            }
            return r
        }
    }

    /// A point on a rectangle, as BTT names them.
    public enum Corner: Equatable, Sendable {
        case center, topLeft, topRight, bottomLeft, bottomRight, top, bottom, left, right

        var isRight: Bool { self == .topRight || self == .bottomRight || self == .right }
        var isBottom: Bool { self == .bottomLeft || self == .bottomRight || self == .bottom }

        func point(of r: Rect) -> (x: Double, y: Double) {
            switch self {
            case .center: return (r.midX, r.midY)
            case .topLeft: return (r.minX, r.minY)
            case .topRight: return (r.maxX, r.minY)
            case .bottomLeft: return (r.minX, r.maxY)
            case .bottomRight: return (r.maxX, r.maxY)
            case .top: return (r.midX, r.minY)
            case .bottom: return (r.midX, r.maxY)
            case .left: return (r.minX, r.midY)
            case .right: return (r.maxX, r.midY)
            }
        }

        func rect(placing p: (x: Double, y: Double), w: Double, h: Double) -> Rect {
            switch self {
            case .center: return Rect(x: p.x - w / 2, y: p.y - h / 2, w: w, h: h)
            case .topLeft: return Rect(x: p.x, y: p.y, w: w, h: h)
            case .topRight: return Rect(x: p.x - w, y: p.y, w: w, h: h)
            case .bottomLeft: return Rect(x: p.x, y: p.y - h, w: w, h: h)
            case .bottomRight: return Rect(x: p.x - w, y: p.y - h, w: w, h: h)
            case .top: return Rect(x: p.x - w / 2, y: p.y, w: w, h: h)
            case .bottom: return Rect(x: p.x - w / 2, y: p.y - h, w: w, h: h)
            case .left: return Rect(x: p.x, y: p.y - h / 2, w: w, h: h)
            case .right: return Rect(x: p.x - w, y: p.y - h / 2, w: w, h: h)
            }
        }
    }

    /// A trigger Paneler can't take over, and why.
    public struct Skipped: Encodable, Equatable, Sendable {
        public var name: String
        public var reason: String
    }

    public struct Result: Equatable, Sendable {
        public var items: [Item]
        public var skipped: [Skipped]
    }

    // MARK: - Reading

    public static func read(_ data: Data) throws -> Result {
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw PanelerError(.badInput, "That isn't BetterTouchTool JSON.",
                             hint: "Export a preset (BetterTouchTool › Presets › Export), or let `paneler import btt` ask BetterTouchTool directly.")
        }
        var reader = Reader()
        reader.walk(json, app: nil)
        return Result(items: reader.items, skipped: reader.skipped)
    }

    /// BTT's id for app-independent triggers.
    static let globalApp = "BT.G"

    struct Reader {
        var items: [Item] = []
        var skipped: [Skipped] = []
        var unnamed = 0

        mutating func walk(_ node: Any, app: String?) {
            if let list = node as? [Any] {
                for n in list { walk(n, app: app) }
                return
            }
            guard let d = node as? [String: Any] else { return }
            // A preset wraps its triggers per app.
            let app = (d["BTTAppBundleIdentifier"] as? String) ?? app
            if isTrigger(d) {
                trigger(d, app: app)
                return
            }
            for (key, value) in d where key == "BTTPresetContent" || key == "BTTTriggers" || key == "triggers" {
                walk(value, app: app)
            }
        }

        func isTrigger(_ d: [String: Any]) -> Bool {
            d["BTTTriggerClass"] != nil || d["BTTTriggerType"] != nil
        }

        mutating func trigger(_ d: [String: Any], app: String?) {
            var actions: [[String: Any]] = []
            collectActions(d, into: &actions)
            let windowActions = actions.filter { Reader.windowAction($0) != nil }
            guard !windowActions.isEmpty else {
                // Folders and groups hold other triggers.
                for key in ["BTTTriggers", "BTTSubTriggers"] { if let sub = d[key] { walk(sub, app: app) } }
                return
            }
            let name = Reader.name(of: d) ?? windowActions.compactMap { $0["BTTActionMoveResizeName"] as? String }.first
            let label = name ?? shortcutLabel(d) ?? "BetterTouchTool trigger"
            if (d["BTTEnabled"] as? NSNumber)?.intValue == 0 || (d["BTTEnabled2"] as? NSNumber)?.intValue == 0 {
                skipped.append(Skipped(name: label, reason: "It's turned off in BetterTouchTool."))
                return
            }
            if let app, app != BTTImport.globalApp, !app.isEmpty {
                skipped.append(Skipped(name: label, reason: "It only works in \(app). Paneler positions work in every app."))
                return
            }
            var notes: [String] = []
            if windowActions.count > 1 {
                notes.append("BetterTouchTool runs \(windowActions.count) window actions here; Paneler kept the last, which is where the window ends up.")
            }
            let last = windowActions.last!
            let placement: Placement
            switch Reader.windowAction(last)! {
            case .failure(let f):
                skipped.append(Skipped(name: label, reason: f.reason))
                return
            case .success(let (p, actionNotes)):
                placement = p
                notes += actionNotes
            }
            var item = Item(name: name, shortcut: nil, shortcutProblem: nil, placement: placement, notes: notes)
            keyboardShortcut(d, into: &item)
            items.append(item)
        }

        /// Actions run by the trigger, in order: the trigger itself (older BTT
        /// stores its first action there), then its action lists.
        func collectActions(_ d: [String: Any], into out: inout [[String: Any]]) {
            if d["BTTPredefinedActionType"] != nil { out.append(d) }
            for key in ["BTTActionsToExecute", "BTTAdditionalActions"] {
                for a in (d[key] as? [[String: Any]]) ?? [] {
                    // Skip disabled actions; descend into action groups.
                    if (a["BTTEnabled"] as? NSNumber)?.intValue == 0 { continue }
                    collectActions(a, into: &out)
                }
            }
        }

        static func name(of d: [String: Any]) -> String? {
            guard let s = (d["BTTTriggerName"] as? String) ?? (d["BTTTriggerTypeDescription"] as? String) else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            // BTT fills the description with the gesture's own name when there's no custom one.
            if t.isEmpty || t == (d["BTTTriggerTypeDescriptionReadOnly"] as? String) { return nil }
            return t
        }

        func keyCode(_ d: [String: Any]) -> Int? {
            guard d["BTTTriggerClass"] as? String == "BTTTriggerTypeKeyboardShortcut",
                  let code = (d["BTTShortcutKeyCode"] as? NSNumber)?.intValue, (0...0xFFFF).contains(code) else { return nil }
            return code
        }

        func shortcutLabel(_ d: [String: Any]) -> String? {
            var item = Item(name: nil, placement: .absolute(Rect(x: 0, y: 0, w: 0, h: 0)), notes: [])
            keyboardShortcut(d, into: &item)
            return item.shortcut.map { "BTT \($0)" }
        }

        func keyboardShortcut(_ d: [String: Any], into item: inout Item) {
            guard let code = keyCode(d) else {
                if let cls = d["BTTTriggerClass"] as? String, cls != "BTTTriggerTypeKeyboardShortcut" {
                    item.notes.append("In BetterTouchTool this runs from a \(Reader.triggerKind(cls)), which Paneler can't copy. Give the position a shortcut in Paneler.")
                }
                return
            }
            let flags = UInt((d["BTTShortcutModifierKeys"] as? NSNumber)?.uintValue ?? 0)
            var mods: Shortcut.Modifiers = []
            if flags & (1 << 20) != 0 { mods.insert(.command) }
            if flags & (1 << 17) != 0 { mods.insert(.shift) }
            if flags & (1 << 19) != 0 { mods.insert(.option) }
            if flags & (1 << 18) != 0 { mods.insert(.control) }
            if flags & (1 << 23) != 0 {
                item.shortcutProblem = "It uses fn, which macOS doesn't allow in a global shortcut."
                return
            }
            do {
                item.shortcut = try Shortcut(keyCode: UInt32(code), modifiers: mods).description
            } catch let e as PanelerError {
                item.shortcutProblem = e.message
            } catch {
                item.shortcutProblem = "\(error)"
            }
        }

        static func triggerKind(_ cls: String) -> String {
            switch cls {
            case let c where c.contains("Touchpad") || c.contains("Trackpad"): return "trackpad gesture"
            case let c where c.contains("MagicMouse") || c.contains("Mouse"): return "mouse gesture"
            case let c where c.contains("Drawing"): return "drawing"
            case let c where c.contains("TouchBar"): return "Touch Bar button"
            case let c where c.contains("KeySequence"): return "key sequence"
            case let c where c.contains("Named"): return "named trigger"
            default: return "trigger"
            }
        }

        /// The placement an action makes, or why Paneler can't make it; nil for
        /// actions that don't place windows.
        static func windowAction(_ a: [String: Any]) -> Swift.Result<(Placement, [String]), FailureReason>? {
            guard let type = (a["BTTPredefinedActionType"] as? NSNumber)?.intValue else { return nil }
            if let f = fractions[type] {
                let step = Step.fraction(x: f.0, y: f.1, w: f.2, h: f.3)
                return .success((.relative(Relative(pin: nil, visible: true, steps: [step])), []))
            }
            switch type {
            case 446: return specificPosition(a)
            case 251: return customMoveResize(a)
            case 47: return .success((.action(.nextDisplay), []))
            case 48: return .failure(FailureReason(
                "It maximizes the window on the next display. Paneler moves it there keeping its size (Move to Next Display); add a Maximize position for the rest."))
            case 97, 98: return .failure(FailureReason(
                "It centers the window at its current size. Paneler positions always set an exact frame."))
            default: return nil
            }
        }

        /// BTT's fixed snaps, as fractions of the visible area.
        static let fractions: [Int: (Double, Double, Double, Double)] = [
            21: (0, 0, 1, 1),
            19: (0, 0, 0.5, 1), 20: (0.5, 0, 0.5, 1),
            96: (0, 0, 1, 0.5), 95: (0, 0.5, 1, 0.5),
            90: (0, 0, 0.5, 0.5), 92: (0.5, 0, 0.5, 0.5), 91: (0, 0.5, 0.5, 0.5), 93: (0.5, 0.5, 0.5, 0.5),
            108: (0, 0, 1.0 / 3, 1), 109: (1.0 / 3, 0, 1.0 / 3, 1), 110: (2.0 / 3, 0, 1.0 / 3, 1),
            174: (0, 0, 2.0 / 3, 1), 175: (1.0 / 3, 0, 2.0 / 3, 1),
        ]

        static func specificPosition(_ a: [String: Any]) -> Swift.Result<(Placement, [String]), FailureReason> {
            let text = (a["BTTGenericActionConfig"] as? String) ?? ""
            let numbers = numbersIn(text)
            guard numbers.count >= 4, numbers[2] > 0, numbers[3] > 0 else {
                return .failure(FailureReason("Its position and size (\"\(text)\") couldn't be read."))
            }
            return .success((.absolute(Rect(x: numbers[0], y: numbers[1], w: numbers[2], h: numbers[3])), []))
        }

        static func numbersIn(_ s: String) -> [Double] {
            var out: [Double] = []
            var current = ""
            for ch in s + " " {
                if ch.isNumber || ch == "." || (ch == "-" && current.isEmpty) {
                    current.append(ch)
                } else {
                    if let v = Double(current) { out.append(v) }
                    current = ""
                }
            }
            return out
        }

        static func customMoveResize(_ a: [String: Any]) -> Swift.Result<(Placement, [String]), FailureReason> {
            let raw = a["BTTActionMoveResizeConfig"] ?? a["BTTGenericActionConfig"]
            var c: [String: Any]?
            if let s = raw as? String, let data = s.data(using: .utf8) {
                c = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            } else if let d = raw as? [String: Any] {
                c = d
            }
            guard let c else { return .failure(FailureReason("Its move and resize settings couldn't be read.")) }
            return MoveResize(c).parse()
        }
    }

    public struct FailureReason: Error, Equatable, Sendable {
        public var reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// BTT's "Move / Resize Window to Custom Position and Size" settings.
    struct MoveResize {
        let c: [String: Any]
        init(_ c: [String: Any]) { self.c = c }

        func int(_ k: String) -> Int? { (c[k] as? NSNumber)?.intValue ?? (c[k] as? String).flatMap { Int($0) } }
        func num(_ k: String) -> Double { (c[k] as? NSNumber)?.doubleValue ?? (c[k] as? String).flatMap { Double($0) } ?? 0 }
        func flag(_ k: String) -> Bool { int(k) == 1 }

        func fail(_ s: String) -> Swift.Result<(Placement, [String]), FailureReason> { .failure(FailureReason(s)) }

        func parse() -> Swift.Result<(Placement, [String]), FailureReason> {
            var notes: [String] = []
            switch int("BTTActiveOrHoveredWindow") ?? 0 {
            case 0: break
            case 1: notes.append("BetterTouchTool moved the window under the pointer; Paneler moves the focused window.")
            default: return fail("It moves windows picked by title or position in the stack, which Paneler doesn't do.")
            }
            if let kind = int("BTTReferenceKind"), kind != 0 {
                return fail("It's measured from another window, not from the display.")
            }
            if let scope = int("BTTWindowScope"), scope != 0 {
                return fail("It moves several windows at once, which Paneler doesn't do.")
            }
            let pin: Pin?
            switch int("BTTScreensToMove") ?? 0 {
            case 0:
                switch int("BTTOriginDisplay") ?? 1 {
                case 2: pin = .main
                case 3: return fail("It picks the display under the pointer, which Paneler doesn't do.")
                default: pin = nil
                }
            case -3:
                guard let uuid = c["BTTScreenUUID"] as? String, !uuid.isEmpty else { return fail("It names a display BetterTouchTool didn't save.") }
                pin = .uuid(uuid)
            case -4: pin = .builtin
            default: return fail("It moves the window to another display by direction or by the pointer, which Paneler doesn't do.")
            }
            if flag("BTTToggleRestore") { notes.append("Pressing it again doesn't restore the old frame in Paneler.") }

            var steps: [Step]
            if (int("BTTPlacementMode") ?? 0) == 1 || (c["BTTCycleSteps"] as? String).map({ !$0.isEmpty }) == true {
                switch gridSteps() {
                case .failure(let f): return .failure(f)
                case .success(let s): steps = s
                }
                if steps.count > 1 { notes.append("Pressing it again cycles through \(steps.count) frames, as in BetterTouchTool.") }
            } else {
                switch anchored() {
                case .failure(let f): return .failure(f)
                case .success(let s): steps = [.anchored(s)]
                }
            }
            if let ratio = c["BTTAspectRatio"] as? String, !ratio.isEmpty {
                notes.append("Paneler doesn't keep its \(ratio) aspect ratio; the frame is the size before that.")
            }
            var r = Relative(pin: pin, visible: flag("BTTUseVisibleFrame"), steps: steps)
            r.minW = num("BTTMinWidth"); r.maxW = num("BTTMaxWidth")
            r.minH = num("BTTMinHeight"); r.maxH = num("BTTMaxHeight")
            r.constrain = flag("BTTConstrainToScreen")
            return .success((.relative(r), notes))
        }

        static func corner(_ n: Int, area: Bool) -> Corner? {
            // BTTOriginToUse: 5-8 are edge centers; BTTScreenOrigin: 5/6 are the
            // pointer and the window's own position, then 7-10 are edge centers.
            switch n {
            case 0: return .center
            case 1: return .topLeft
            case 2: return .topRight
            case 3: return .bottomLeft
            case 4: return .bottomRight
            default: break
            }
            let edge = area ? n - 2 : n
            switch edge {
            case 5: return .top
            case 6: return .bottom
            case 7: return .left
            case 8: return .right
            default: return nil
            }
        }

        func anchored() -> Swift.Result<Anchored, FailureReason> {
            func f(_ s: String) -> Swift.Result<Anchored, FailureReason> { .failure(FailureReason(s)) }
            guard flag("BTTChangeWindowWidth"), flag("BTTChangeWindowHeight") else {
                return f("It keeps the window's own width or height. Paneler positions always set both.")
            }
            guard flag("BTTChangeXOrigin"), flag("BTTChangeYOrigin") else {
                return f("It keeps the window where it is on one axis. Paneler positions always set both.")
            }
            let screenOrigin = int("BTTScreenOrigin") ?? 1
            if screenOrigin == 5 || screenOrigin == 6 { return f("It places the window relative to the pointer or to itself, not to the display.") }
            guard let windowPoint = MoveResize.corner(int("BTTOriginToUse") ?? 1, area: false),
                  let areaPoint = MoveResize.corner(screenOrigin, area: true) else {
                return f("It uses an anchor Paneler doesn't know.")
            }
            func offset(_ unitKey: String, _ abs: String, _ rel: String, flip: Bool) -> Anchored.Offset {
                let sign = flip ? -1.0 : 1.0
                switch int(unitKey) ?? 0 {
                case 1: return .percentOfArea(sign * num(rel))
                case 2: return .percentOfWindow(sign * num(rel))
                default: return .points(sign * num(abs))
                }
            }
            func length(_ modeKey: String, abs: String, rel: String, plus: String, fillA: String, fillB: String) -> Anchored.Length? {
                switch int(modeKey) ?? 0 {
                case 0: return .points(num(abs))
                case 1: return .percent(num(rel), plus: num(plus))
                case 2: return (flag(fillA) || flag(fillB)) ? .fill : nil
                default: return nil
                }
            }
            guard let w = length("BTTChangeWidthRelative", abs: "BTTNewWindowWidthAbsolute", rel: "BTTNewWindowWidthRelative",
                                 plus: "BTTNewWindowWidthAbsoluteAddition", fillA: "BTTFillRight", fillB: "BTTFillLeft"),
                  let h = length("BTTChangeHeightRelative", abs: "BTTNewWindowHeightAbsolute", rel: "BTTNewWindowHeightRelative",
                                 plus: "BTTNewWindowHeightAbsoluteAddition", fillA: "BTTFillBottom", fillB: "BTTFillTop") else {
                return f("It grows or shrinks the window by an amount, which depends on its current size.")
            }
            // A fill grows from the window's placed side toward the far edge; it
            // only makes sense when that side is an edge of the window.
            if w == .fill {
                let fillLeft = flag("BTTFillLeft")
                if fillLeft != windowPoint.isRight || windowPoint == .center || windowPoint == .top || windowPoint == .bottom {
                    return f("It fills the width from a point Paneler can't place.")
                }
            }
            if h == .fill {
                let fillTop = flag("BTTFillTop")
                if fillTop != windowPoint.isBottom || windowPoint == .center || windowPoint == .left || windowPoint == .right {
                    return f("It fills the height from a point Paneler can't place.")
                }
            }
            var a = Anchored(windowPoint: windowPoint, areaPoint: areaPoint,
                             dx: offset("BTTChangeXOriginRelative", "BTTNewXAbsolute", "BTTNewXRelative", flip: false),
                             // BTT stores y offsets as positive = up.
                             dy: offset("BTTChangeYOriginRelative", "BTTNewYAbsolute", "BTTNewYRelative", flip: true),
                             w: w, h: h)
            a.margin = num("BTTMargin")
            a.marginPercent = int("BTTMarginUnit") == 1
            return .success(a)
        }

        /// Grid cells, as fractions with a gap. Steps "2/3, 1-2/3" cycle.
        func gridSteps() -> Swift.Result<[Step], FailureReason> {
            let gap = num("BTTGridGap")
            if let text = c["BTTCycleSteps"] as? String, !text.isEmpty {
                var steps: [Step] = []
                for part in text.split(separator: ",") {
                    guard let cell = MoveResize.cell(String(part)) else {
                        return .failure(FailureReason("Its cycle \"\(text)\" couldn't be read."))
                    }
                    steps.append(MoveResize.gridCell(cell, gap: gap))
                }
                return .success(steps)
            }
            let cols = max(1, int("BTTGridColumns") ?? 1), rows = max(1, int("BTTGridRows") ?? 1)
            let col = max(1, int("BTTGridColumn") ?? 1), row = max(1, int("BTTGridRow") ?? 1)
            let cspan = max(1, int("BTTGridColumnSpan") ?? 1), rspan = max(1, int("BTTGridRowSpan") ?? 1)
            if flag("BTTGridAutoAssign") { return .failure(FailureReason("It spreads several windows over a grid, which Paneler doesn't do.")) }
            guard col + cspan - 1 <= cols, row + rspan - 1 <= rows else {
                return .failure(FailureReason("Its grid cell lies outside its grid."))
            }
            return .success([MoveResize.gridCell(Cell(col: col, lastCol: col + cspan - 1, cols: cols,
                                                      row: row, lastRow: row + rspan - 1, rows: rows), gap: gap)])
        }

        struct Cell: Equatable { var col, lastCol, cols, row, lastRow, rows: Int }

        /// "column[-lastColumn]/columns[:row[-lastRow]/rows]", 1-based.
        static func cell(_ s: String) -> Cell? {
            let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":").map(String.init)
            guard (1...2).contains(parts.count), let x = span(parts[0]) else { return nil }
            let y = parts.count == 2 ? span(parts[1]) : (1, 1, 1)
            guard let y else { return nil }
            return Cell(col: x.0, lastCol: x.1, cols: x.2, row: y.0, lastRow: y.1, rows: y.2)
        }

        static func span(_ s: String) -> (Int, Int, Int)? {
            let halves = s.split(separator: "/").map(String.init)
            guard halves.count == 2, let total = Int(halves[1].trimmingCharacters(in: .whitespaces)), total >= 1 else { return nil }
            let ends = halves[0].split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard (1...2).contains(ends.count), let first = ends[0], let last = ends.last!, first >= 1, last >= first, last <= total else { return nil }
            return (first, last, total)
        }

        static func gridCell(_ c: Cell, gap: Double) -> Step {
            .grid(Grid(col: c.col, lastCol: c.lastCol, cols: c.cols, row: c.row, lastRow: c.lastRow, rows: c.rows, gap: gap))
        }
    }
}
