/// Which app's window a command means when it names no window: a shortcut,
/// `perch snap` and `perch move` without --app or --window.
///
/// Never Perch itself. Perch's windows (Settings, Welcome, Capture) are in
/// front while someone sets up shortcuts, and Accessibility calls into one's
/// own process run AppKit on the calling thread: moving a Perch window from the
/// agent queue crashed Perch (0.1.7, "Must only be used from the main thread").
/// With Perch in front, the window meant is the one just behind it.
public enum FrontWindow {
    /// - Parameters:
    ///   - focused: the app Accessibility reports as focused, if any.
    ///   - frontmost: the app macOS reports as frontmost, if any.
    ///   - onScreen: the owners of the normal windows on screen, front to back.
    ///     Read only when neither of the above names another app.
    ///   - own: Perch's process id.
    public static func app(focused: Int32?, frontmost: Int32?, onScreen: () -> [Int32], own: Int32) -> Int32? {
        for pid in [focused, frontmost].compactMap({ $0 }) where pid != 0 && pid != own {
            return pid
        }
        return onScreen().first { $0 != 0 && $0 != own }
    }
}
