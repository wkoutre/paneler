import Testing
@testable import PerchCore

/// Which app's window a shortcut, `perch snap` or `perch move` means when no
/// window is named. Perch is pid 10 throughout.
@Suite struct FrontWindowTests {
    let perch: Int32 = 10

    @Test func theFocusedAppWhenItIsntPerch() {
        #expect(FrontWindow.of(focused: 20, frontmost: 20, own: perch) == .app(20))
    }

    /// The crash in 0.1.7: with Settings in front, a shortcut picked Perch's own
    /// window, and moving it through Accessibility ran AppKit off the main thread.
    /// Now nothing is picked, and the shortcut says why.
    @Test func perchWhenPerchIsFocusedAndFrontmost() {
        #expect(FrontWindow.of(focused: perch, frontmost: perch, own: perch) == .perch)
        #expect(FrontWindow.of(focused: nil, frontmost: perch, own: perch) == .perch)
        #expect(FrontWindow.of(focused: 0, frontmost: perch, own: perch) == .perch)
    }

    @Test func theFrontmostAppWhenAccessibilityNamesNoneOrPerch() {
        #expect(FrontWindow.of(focused: nil, frontmost: 20, own: perch) == .app(20))
        #expect(FrontWindow.of(focused: 0, frontmost: 20, own: perch) == .app(20))
        #expect(FrontWindow.of(focused: perch, frontmost: 20, own: perch) == .app(20))
    }

    @Test func noneWhenNoAppIsInFront() {
        #expect(FrontWindow.of(focused: nil, frontmost: nil, own: perch) == .none)
        #expect(FrontWindow.of(focused: 0, frontmost: nil, own: perch) == .none)
    }

    /// Shortcuts, `perch snap`/`move` and capture all return it, so it names
    /// no single command, and its hint gives the CLI's way out too.
    @Test func theMessageSaysPerchLeavesItsOwnWindowsAlone() {
        #expect(FrontWindow.perchInFront.code == .noWindow)
        #expect(FrontWindow.perchInFront.message == "Perch doesn't snap or save its own windows.")
        #expect(FrontWindow.perchInFront.hint?.contains("--app or --window") == true)
    }
}
