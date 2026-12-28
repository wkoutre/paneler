import Foundation

/// Every failure Paneler reports: a stable code agents can act on, a sentence for
/// people, and a hint that says what to do next.
public struct PanelerError: Error, Equatable, Sendable, CustomStringConvertible {
    public var code: Code
    public var message: String
    public var hint: String?

    public init(_ code: Code, _ message: String, hint: String? = nil) {
        self.code = code
        self.message = message
        self.hint = hint
    }

    public var description: String { hint.map { "\(message) \($0)" } ?? message }

    public enum Code: String, Codable, Sendable {
        case noAccessibility = "NO_ACCESSIBILITY"
        case noWindow = "NO_WINDOW"
        case windowFullscreen = "WINDOW_FULLSCREEN"
        case windowMinimized = "WINDOW_MINIMIZED"
        case noDisplay = "NO_DISPLAY"
        case unknownDisplay = "UNKNOWN_DISPLAY"
        case displayNotConnected = "DISPLAY_NOT_CONNECTED"
        /// Moving to the next or previous display with only one connected.
        case oneDisplay = "ONE_DISPLAY"
        case unknownPosition = "UNKNOWN_POSITION"
        case positionExists = "POSITION_EXISTS"
        case unknownLayout = "UNKNOWN_LAYOUT"
        case layoutExists = "LAYOUT_EXISTS"
        case noFrameForDisplay = "NO_FRAME_FOR_DISPLAY"
        case badShortcut = "BAD_SHORTCUT"
        case shortcutTaken = "SHORTCUT_TAKEN"
        case badInput = "BAD_INPUT"
        case badConfig = "BAD_CONFIG"
        case unsafeConfig = "UNSAFE_CONFIG"
        /// The folder chosen for sync, or the paneler.json in it, isn't there.
        case settingsMissing = "SETTINGS_MISSING"
        case ioFailed = "IO_FAILED"
        case moveFailed = "MOVE_FAILED"
        /// `windows.restore`: Paneler didn't snap that window, or it was resized since.
        case notSnapped = "NOT_SNAPPED"
        case unknownCommand = "UNKNOWN_COMMAND"
        case notAvailable = "NOT_AVAILABLE"
        /// No control in the window matches what `ui press` or `ui type` named.
        case noControl = "NO_CONTROL"
        /// Several controls match; pass an id, --index or --kind.
        case ambiguousControl = "AMBIGUOUS_CONTROL"
        /// The window changed since the control was listed, and it's gone.
        case staleControl = "STALE_CONTROL"
        /// The app has no Accessibility tree to read, so it has no controls to list.
        case noControls = "NO_CONTROLS"
        /// `folders jump`: no app shows macOS's Open or Save window.
        case noDialog = "NO_DIALOG"
        /// The folder isn't there, or a Finder window doesn't show which one it is in.
        case noFolder = "NO_FOLDER"
        /// The Open or Save window didn't take the folder.
        case dialogFailed = "DIALOG_FAILED"
        /// System Settings and the like: Paneler never presses or types there.
        case protectedApp = "PROTECTED_APP"
    }
}
