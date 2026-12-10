import Foundation

/// Snap animation: a snapped window glides to its new place instead of
/// jumping there. Off unless you turn it on, like Rectangle's. It covers every
/// move of one window (a position's shortcut, `paneler snap` and `move`, a
/// drop at an edge or on a zone); putting a whole layout back stays instant.
public struct AnimationSettings: Codable, Equatable, Sendable {
    /// Nil means off.
    public var enabled: Bool?
    /// How long the glide takes, in milliseconds. Nil means `defaultDuration`.
    public var duration: Int?
    /// Nil means ease out.
    public var easing: Easing?

    public init(enabled: Bool? = nil, duration: Int? = nil, easing: Easing? = nil) {
        self.enabled = enabled
        self.duration = duration
        self.easing = easing
    }

    public var isEnabled: Bool { enabled ?? false }
    /// A hand-edited duration outside `durations` is held to it (`config check` warns).
    public var effectiveDuration: Int {
        min(max(duration ?? AnimationSettings.defaultDuration, AnimationSettings.durations.lowerBound), AnimationSettings.durations.upperBound)
    }
    public var effectiveEasing: Easing { easing ?? .easeOut }
    /// Nothing changed from the defaults, so paneler.json leaves the key out.
    public var isDefault: Bool { enabled == nil && duration == nil && easing == nil }

    public static let defaultDuration = 200
    /// Shorter than this can't show two frames; longer gets in the way.
    public static let durations = 50...1000
    /// What the Settings menu offers; any whole number in `durations` works from the CLI.
    public static let presets = [100, 150, 200, 250, 300, 400, 500]
}

/// How the glide speeds up and slows down.
public enum Easing: String, Codable, Sendable, CaseIterable {
    /// Starts fast, settles gently. The default.
    case easeOut = "ease-out"
    /// Starts and ends gently.
    case easeInOut = "ease-in-out"
    /// Starts very fast, then a long soft landing.
    case snappy
    /// One speed throughout.
    case linear

    public var name: String {
        switch self {
        case .easeOut: return "Ease out"
        case .easeInOut: return "Ease in and out"
        case .snappy: return "Snappy"
        case .linear: return "Linear"
        }
    }

    /// How far along the glide is, 0...1, when `t` (0...1) of its time has passed.
    /// Never overshoots: a window pushed past its place would hit the screen
    /// edge, and macOS would hold it there for a frame.
    public func value(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        switch self {
        case .easeOut: return 1 - pow(1 - t, 3)
        case .easeInOut: return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .snappy: return 1 - pow(1 - t, 5)
        case .linear: return t
        }
    }
}

/// One planned glide of one window.
public struct SnapAnimation: Equatable, Sendable {
    public var from: Rect
    public var to: Rect
    /// Seconds.
    public var duration: Double
    public var easing: Easing

    public init(from: Rect, to: Rect, duration: Double, easing: Easing) {
        self.from = from
        self.to = to
        self.duration = duration
        self.easing = easing
    }

    /// The glide for moving a window from `from` to `to`, or nil when it
    /// should jump: animation is off, the window barely moves, or it changes
    /// display. Between displays the app limits the window's size to the
    /// display it's on partway, and displays can differ in scale, so a glide
    /// there stutters; Rectangle doesn't animate those either.
    public static func plan(_ settings: AnimationSettings, from: Rect, to: Rect, displays: [DisplayInfo]) -> SnapAnimation? {
        guard settings.isEnabled else { return nil }
        let moves = [from.x - to.x, from.y - to.y, from.maxX - to.maxX, from.maxY - to.maxY].map(abs).max() ?? 0
        guard moves >= minimumMove else { return nil }
        if !displays.isEmpty, displayFor(window: from, in: displays)?.id != displayFor(window: to, in: displays)?.id { return nil }
        return SnapAnimation(from: from, to: to, duration: Double(settings.effectiveDuration) / 1000, easing: settings.effectiveEasing)
    }

    /// Points; a smaller move is over before a frame could show it.
    static let minimumMove = 2.0

    /// Where the window is when `elapsed` seconds have passed, in whole points.
    public func frame(at elapsed: Double) -> Rect {
        let p = easing.value(duration > 0 ? elapsed / duration : 1)
        func mix(_ a: Double, _ b: Double) -> Double { (a + (b - a) * p).rounded() }
        return Rect(x: mix(from.x, to.x), y: mix(from.y, to.y), w: mix(from.w, to.w), h: mix(from.h, to.h))
    }

    /// Which of a window's two Accessibility attributes to write to go from
    /// `current` to `next`, and in what order. Each write shows on screen
    /// alone, so: only what changes, and size first when the window shrinks
    /// on either axis (moving first would carry the bigger window to the
    /// smaller one's place for a moment, over the screen edge), else position
    /// first (growing first would push the far edge out for a moment).
    public static func writes(from current: Rect, to next: Rect) -> [FrameAttribute] {
        let sizes = current.w != next.w || current.h != next.h
        let moves = current.x != next.x || current.y != next.y
        switch (sizes, moves) {
        case (false, false): return []
        case (true, false): return [.size]
        case (false, true): return [.position]
        case (true, true): return next.w < current.w || next.h < current.h ? [.size, .position] : [.position, .size]
        }
    }
}

public enum FrameAttribute: Sendable, Equatable { case position, size }

extension Agent {
    public struct AnimationStatus: Encodable {
        var enabled: Bool
        /// Milliseconds.
        var duration: Int
        var easing: String
        var easings: [Choice]
        /// macOS's Reduce Motion; while on, windows never animate. Nil when only the app can tell.
        var reduceMotion: Bool?
        var notes: [String]
        struct Choice: Encodable { var id: String; var name: String }
    }

    func animationStatus() throws -> AnimationStatus {
        let a = try store.load().animation
        let reduce = host.reduceMotion()
        var notes: [String] = []
        if reduce == true, a.isEnabled {
            notes.append("Reduce Motion is on in System Settings › Accessibility › Display, so windows snap without animating.")
        }
        notes.append("Moving a window to another display, and putting a layout back, never animate.")
        return AnimationStatus(enabled: a.isEnabled, duration: a.effectiveDuration, easing: a.effectiveEasing.rawValue,
                               easings: Easing.allCases.map { .init(id: $0.rawValue, name: $0.name) },
                               reduceMotion: reduce, notes: notes)
    }

    /// `animation.set`: `enabled` (bool), `duration` (milliseconds), `easing`.
    func animationSet(_ input: Input, _ config: inout PanelerConfig) throws -> AnimationSettings {
        guard input.has("enabled") || input.has("duration") || input.has("easing") else {
            throw PanelerError(.badInput, "Say what to change: enabled, duration or easing.",
                             hint: "e.g. `paneler animation set --enabled on --duration 200 --easing ease-out`.")
        }
        if input.has("enabled") {
            // Off is the default, so it's left out of paneler.json.
            config.animation.enabled = (try input.bool("enabled") ?? false) ? true : nil
        }
        if let ms = try input.int("duration") {
            let range = AnimationSettings.durations
            guard range.contains(ms) else {
                throw PanelerError(.badInput, "duration must be \(range.lowerBound) to \(range.upperBound) milliseconds.",
                                 hint: "e.g. `paneler animation set --duration \(AnimationSettings.defaultDuration)`.")
            }
            config.animation.duration = ms == AnimationSettings.defaultDuration ? nil : ms
        }
        if let easing = try input.enumValue("easing", Easing.self) {
            config.animation.easing = easing == .easeOut ? nil : easing
        }
        return config.animation
    }
}
