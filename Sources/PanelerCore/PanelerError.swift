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
        case ioFailed = "IO_FAILED"
        case moveFailed = "MOVE_FAILED"
        case unknownCommand = "UNKNOWN_COMMAND"
        case notAvailable = "NOT_AVAILABLE"
    }
}
