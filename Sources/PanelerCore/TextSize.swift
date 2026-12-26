import Foundation

/// How large Paneler draws its own text: Settings, the tour, the panels, and
/// what it shows over the screen (General › Text size). Rows, buttons and
/// icons are drawn to the same scale, so a larger size is a larger interface,
/// not only larger letters in the same boxes.
///
/// Kept per Mac (LocalState, local.json), not in paneler.json: what reads well
/// depends on the display, so a folder shared between Macs doesn't carry it.
public enum TextSize: String, CaseIterable, Sendable {
    case small
    case standard = "default"
    case large, larger, largest

    /// Body text at the standard size (the macOS standard). Every length in
    /// the design is drawn for it.
    public static let standardPoints: Double = 13

    /// Body text at this size, in points.
    public var points: Double {
        switch self {
        case .small: 12
        case .standard: Self.standardPoints
        case .large: 14
        case .larger: 16
        case .largest: 18
        }
    }

    /// How many times the standard size this one is.
    public var scale: Double { points / Self.standardPoints }

    public var label: String { self == .standard ? "Default" : rawValue.capitalized }

    /// As a list of sizes shows it: "Large (14 pt)".
    public var title: String { "\(label) (\(Int(points)) pt)" }

    /// A length drawn for standard text (a row's height, an icon's side) at
    /// this size, in whole points so its edges stay sharp.
    public func length(_ standard: Double) -> Double { (standard * scale).rounded() }

    /// A window drawn `width` by `height` for standard text, at this size:
    /// larger for larger text, never past the `room` on its screen, and never
    /// smaller than drawn.
    public func window(_ width: Double, _ height: Double, room: (w: Double, h: Double)?) -> (w: Double, h: Double) {
        let by = max(1, scale)
        func side(_ drawn: Double, _ most: Double?) -> Double {
            max(drawn, min((drawn * by).rounded(), most ?? .infinity))
        }
        return (side(width, room?.w), side(height, room?.h))
    }
}

// `paneler text-size …`, and the same choice in General and the tour.

extension Agent {
    static let textSizeCommands = ["text-size.get", "text-size.set"]

    public struct TextSizeView: Encodable {
        var size: String
        /// Body text, in points.
        var points: Int
        var sizes: [String]
        var note: String
    }

    func textSize(_ command: String, _ input: Input) throws -> TextSizeView {
        var local = LocalState.load(from: locations.local)
        if command == "text-size.set" {
            let names = TextSize.allCases.map(\.rawValue).joined(separator: ", ")
            let name = try input.requireString("size")
            guard let size = TextSize(rawValue: name) else {
                throw PanelerError(.badInput, "There's no text size \"\(name)\". Sizes: \(names).", hint: "Run `paneler text-size get`.")
            }
            // The folder in use, should local.json have become unreadable since
            // Paneler started: saving a size must not lose it.
            if local.settingsFolder == nil, locations.settings.path != locations.local.path {
                local.settingsFolder = locations.settings.path
            }
            local.textSize = size == .standard ? nil : size.rawValue
            try local.save(to: locations.local)
            host.textSizeChanged(size)
        }
        return TextSizeView(size: local.size.rawValue, points: Int(local.size.points), sizes: TextSize.allCases.map(\.rawValue),
                            note: "This Mac only. Paneler's windows, toasts and keyboard hints use it.")
    }
}
