import Testing
@testable import PerchCore

/// Which app's window a shortcut, `perch snap` or `perch move` means when no
/// window is named. Perch is pid 10 throughout.
@Suite struct FrontWindowTests {
    let perch: Int32 = 10

    @Test func theFocusedAppWhenItIsntPerch() {
        #expect(FrontWindow.app(focused: 20, frontmost: 20, onScreen: { [20, 30] }, own: perch) == 20)
    }

    /// The crash in 0.1.7: with Settings in front, a shortcut picked Perch's own
    /// window, and moving it through Accessibility ran AppKit off the main thread.
    @Test func neverPerchWhenPerchIsFocusedAndFrontmost() {
        #expect(FrontWindow.app(focused: perch, frontmost: perch, onScreen: { [perch, 30, 20] }, own: perch) == 30)
    }

    @Test func theFrontmostAppWhenAccessibilityNamesNoneOrPerch() {
        #expect(FrontWindow.app(focused: nil, frontmost: 20, onScreen: { [30, 20] }, own: perch) == 20)
        #expect(FrontWindow.app(focused: perch, frontmost: 20, onScreen: { [30, 20] }, own: perch) == 20)
    }

    /// The on-screen list costs a window-server call, so it is read only when
    /// Accessibility and the frontmost app both name nothing but Perch.
    @Test func readsOnScreenWindowsOnlyWhenNeeded() {
        var reads = 0
        let onScreen: () -> [Int32] = { reads += 1; return [30] }
        #expect(FrontWindow.app(focused: 20, frontmost: 20, onScreen: onScreen, own: perch) == 20)
        #expect(reads == 0)
        #expect(FrontWindow.app(focused: perch, frontmost: perch, onScreen: onScreen, own: perch) == 30)
        #expect(reads == 1)
    }

    @Test func noAppWhenOnlyPerchHasWindows() {
        #expect(FrontWindow.app(focused: perch, frontmost: perch, onScreen: { [perch] }, own: perch) == nil)
        #expect(FrontWindow.app(focused: nil, frontmost: nil, onScreen: { [] }, own: perch) == nil)
    }
}
