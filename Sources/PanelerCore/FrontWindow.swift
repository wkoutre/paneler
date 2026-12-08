/// Which app's window a command means when it names no window: a shortcut,
/// `paneler snap`, `paneler move` and capture without --app or --window.
///
/// Never Paneler itself. Paneler's windows (Settings, Welcome, Capture) are in
/// front while someone sets up shortcuts, and Accessibility calls into one's
/// own process run AppKit on the calling thread: moving a Paneler window from the
/// agent queue crashed Paneler (0.1.7, "Must only be used from the main thread").
/// With Paneler in front, nothing moves and the person is told why.
public enum FrontWindow: Equatable, Sendable {
    /// The app whose focused window the command means.
    case app(Int32)
    /// Paneler's own window is in front.
    case paneler
    /// No app is in front.
    case none

    /// - Parameters:
    ///   - focused: the app Accessibility reports as focused, if any.
    ///   - frontmost: the app macOS reports as frontmost, if any.
    ///   - own: Paneler's process id.
    public static func of(focused: Int32?, frontmost: Int32?, own: Int32) -> FrontWindow {
        let candidates = [focused, frontmost].compactMap { $0 }.filter { $0 != 0 }
        if let pid = candidates.first(where: { $0 != own }) { return .app(pid) }
        return candidates.isEmpty ? .none : .paneler
    }

    /// What a command that needs the front window says when Paneler's own
    /// window is in front: a shortcut shows it in the HUD, the CLI returns it,
    /// and the Capture panel shows no window until another app is clicked.
    public static let panelerInFront = PanelerError(
        .noWindow, "Paneler doesn't snap or save its own windows.",
        hint: "Click the window you want, then press the shortcut again, or pass --app or --window."
    )
}
