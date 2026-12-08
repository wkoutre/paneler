import Foundation

/// Where a snap will put a window, and why.
public struct Placement: Codable, Equatable, Sendable {
    public var position: String
    /// Key of the display it lands on.
    public var display: String
    public var displayID: UInt32
    /// Index into the position's frames, nil when scaled.
    public var frameIndex: Int?
    /// The display key the frame was scaled from (fallback "scale").
    public var scaledFrom: String?
    /// Global top-left space, points.
    public var target: Rect
    /// Target relative to the display's top-left corner, as paneler.json writes it.
    public var targetOnDisplay: Rect
}

public enum PositionResolver {
    /// Picks the display and frame for `position` given where `window` is now.
    public static func resolve(
        position: Position, config: PanelerConfig, window: WindowInfo, displays: [DisplayInfo], displayOverride: String? = nil
    ) throws -> Placement {
        let names = DisplayMatcher.assign(config.displays, to: displays)
        let display: DisplayInfo
        if let key = displayOverride ?? position.display {
            guard config.displays[key] != nil else {
                throw PanelerError(.unknownDisplay, "No display is named \"\(key)\".", hint: "Run `paneler displays list` to see the names.")
            }
            guard let d = displays.first(where: { names[$0.id] == key }) else {
                throw PanelerError(.displayNotConnected, "\(title(key, config)) isn't connected.")
            }
            display = d
        } else {
            guard let d = displayFor(window: window.frame, in: displays) else {
                throw PanelerError(.noDisplay, "macOS reports no displays.")
            }
            display = d
        }
        // An unnamed display only has the position's every-display ("*") frames.
        let key = names[display.id]
        let candidates = key.map { frames(of: position, for: $0, size: display.size) }
            ?? position.frames.enumerated().filter { $0.element.display == FrameSpec.anyDisplay }.map { ($0.offset, $0.element) }
        if !candidates.isEmpty {
            let index = nextIndex(candidates.map { $0.1.absolute(in: area($0.1, display)) }, current: window.frame)
            let (frameIndex, spec) = candidates[index]
            let target = spec.absolute(in: area(spec, display))
            return Placement(position: position.id, display: key ?? FrameSpec.anyDisplay, displayID: display.id, frameIndex: frameIndex,
                             scaledFrom: nil, target: target, targetOnDisplay: target.relative(to: display.frame))
        }
        guard let key else {
            throw PanelerError(
                .noFrameForDisplay,
                "\(position.name) has no frame for this display, and it has no name in Paneler yet.",
                hint: "Name it with `paneler displays name \(display.id) --as <key>`, then save a frame with `paneler positions capture \(position.id)`."
            )
        }

        if position.fallback == .scale, let (from, target) = scaled(position, config: config, onto: display, displays: displays, names: names) {
            return Placement(position: position.id, display: key, displayID: display.id, frameIndex: nil,
                             scaledFrom: from, target: target, targetOnDisplay: target.relative(to: display.frame))
        }

        throw PanelerError(
            .noFrameForDisplay,
            "\(position.name) has no frame for \(title(key, config)) at \(display.size).",
            hint: "Put the window where you want it and run `paneler positions capture \(position.id)`, or set \"fallback\": \"scale\"."
        )
    }

    /// The position's frames for display `key` at `size`, most specific first:
    /// frames for exactly this resolution if there are any, else frames for any resolution.
    /// Every place the position puts a window on `display`, in press order,
    /// in global points: its frames there, else a scaled one, else none.
    /// What the Settings window draws, so it matches what snapping does.
    public static func places(
        of position: Position, config: PanelerConfig, on display: DisplayInfo, displays: [DisplayInfo]
    ) -> (places: [Rect], scaled: Bool) {
        let names = DisplayMatcher.assign(config.displays, to: displays)
        if let pin = position.display, names[display.id] != pin { return ([], false) }
        if let key = names[display.id] {
            let mine = frames(of: position, for: key, size: display.size)
            if !mine.isEmpty { return (mine.map { $0.1.absolute(in: area($0.1, display)) }, false) }
        } else {
            let any = position.frames.filter { $0.display == FrameSpec.anyDisplay }
            if !any.isEmpty { return (any.map { $0.absolute(in: area($0, display)) }, false) }
        }
        if position.fallback == .scale, let (_, r) = scaled(position, config: config, onto: display, displays: displays, names: names) {
            return ([r], true)
        }
        return ([], false)
    }

    /// A position with no frame of its own for the display uses its "*" frames.
    public static func frames(of position: Position, for key: String, size: String) -> [(Int, FrameSpec)] {
        var mine = position.frames.enumerated().filter { $0.element.display == key }.map { ($0.offset, $0.element) }
        if mine.isEmpty {
            mine = position.frames.enumerated().filter { $0.element.display == FrameSpec.anyDisplay }.map { ($0.offset, $0.element) }
        }
        let exact = mine.filter { $0.1.size.flatMap(DisplaySize.init) == DisplaySize(size) }
        return exact.isEmpty ? mine.filter { $0.1.size == nil } : exact
    }

    /// Pressing a shortcut again cycles: the frame after the one the window is in.
    static func nextIndex(_ targets: [Rect], current: Rect) -> Int {
        guard let i = targets.firstIndex(where: { $0.isClose(to: current) }) else { return 0 }
        return (i + 1) % targets.count
    }

    static func area(_ spec: FrameSpec, _ d: DisplayInfo) -> Rect {
        spec.effectiveArea == .full ? d.frame : d.visibleFrame
    }

    /// Scales the first frame whose display size is known onto `display`.
    static func scaled(
        _ position: Position, config: PanelerConfig, onto display: DisplayInfo, displays: [DisplayInfo], names: [UInt32: String]
    ) -> (String, Rect)? {
        for spec in position.frames {
            // A percent frame fits any display as it is.
            if spec.unit == .percent { return (spec.display, spec.absolute(in: area(spec, display)).rounded) }
            let connected = displays.first { names[$0.id] == spec.display }
            let sourceSize: DisplaySize? =
                spec.size.flatMap(DisplaySize.init)
                ?? connected.flatMap { DisplaySize($0.size) }
                ?? config.displays[spec.display]?.lastSize.flatMap(DisplaySize.init)
            guard let src = sourceSize else { continue }
            // The source's visible area isn't known while it's disconnected, so
            // proportions are taken from its full size either way.
            let targetArea = area(spec, display)
            let sx = targetArea.w / Double(src.width), sy = targetArea.h / Double(src.height)
            let scaledSpec = FrameSpec(display: spec.display, x: spec.x * sx, y: spec.y * sy,
                                       w: spec.w * sx, h: spec.h * sy, area: spec.area, anchor: spec.anchor)
            return (spec.display, scaledSpec.absolute(in: targetArea).rounded)
        }
        return nil
    }

    static func title(_ key: String, _ config: PanelerConfig) -> String {
        config.displays[key]?.title ?? key
    }
}
