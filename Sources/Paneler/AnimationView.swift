import PanelerCore
import SwiftUI

// MARK: - Snap animation

/// General › Animation: whether snapped windows glide to their place, how
/// long it takes and how it eases. Every control runs `paneler animation set`.
struct AnimationSection: View {
    @ObservedObject var model: Model

    var settings: AnimationSettings { model.config.animation }

    var body: some View {
        DSSection("Animation") {
            Toggle("Animate windows as they snap", isOn: Binding(
                get: { settings.isEnabled },
                set: { model.run("animation.set", ["enabled": .bool($0)]) }))
            if settings.isEnabled {
                SettingRow(title: "Duration", detail: "How long a window takes to reach its place.") {
                    DSPicker(accessibility: "Animation duration",
                             selection: Binding(get: { settings.effectiveDuration },
                                                set: { model.run("animation.set", ["duration": .number(Double($0))]) }),
                             options: AnimationSection.durations(including: settings.effectiveDuration),
                             title: AnimationSection.durationName)
                        .frame(width: DS.scaled(170))
                }
                SettingRow(title: "Style", detail: AnimationSection.detail(settings.effectiveEasing)) {
                    DSPicker(accessibility: "Animation style",
                             selection: Binding(get: { settings.effectiveEasing },
                                                set: { model.run("animation.set", ["easing": .string($0.rawValue)]) }),
                             options: Easing.allCases, title: \.name)
                        .frame(width: DS.scaled(170))
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text(model.reduceMotion && settings.isEnabled
                     ? "Reduce Motion is on in System Settings › Accessibility › Display, so windows snap without animating."
                     : "Moving a window to another display, and putting a layout back, stay instant.")
                    .fixedSize(horizontal: false, vertical: true)
                CommandHint(command: settings.isEnabled
                            ? "paneler animation set --duration \(settings.effectiveDuration) --easing \(settings.effectiveEasing.rawValue)"
                            : "paneler animation set --enabled on")
            }
        }
    }

    /// The menu's durations, plus one set from the CLI that isn't among them.
    static func durations(including current: Int) -> [Int] {
        (AnimationSettings.presets + [current]).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }.sorted()
    }

    static func durationName(_ ms: Int) -> String {
        let name = "\(ms) ms"
        return ms == AnimationSettings.defaultDuration ? "\(name) (default)" : name
    }

    static func detail(_ easing: Easing) -> String {
        switch easing {
        case .easeOut: return "Starts quickly and settles gently."
        case .easeInOut: return "Starts and ends gently."
        case .snappy: return "Leaps most of the way, then eases in."
        case .linear: return "One speed the whole way."
        }
    }
}
