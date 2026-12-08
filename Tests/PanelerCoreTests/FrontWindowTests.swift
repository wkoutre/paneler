import Testing
@testable import PanelerCore

/// Which app's window a shortcut, `paneler snap` or `paneler move` means when no
/// window is named. Paneler is pid 10 throughout.
@Suite struct FrontWindowTests {
    let paneler: Int32 = 10

    @Test func theFocusedAppWhenItIsntPaneler() {
        #expect(FrontWindow.of(focused: 20, frontmost: 20, own: paneler) == .app(20))
    }

    /// The crash in 0.1.7: with Settings in front, a shortcut picked Paneler's own
    /// window, and moving it through Accessibility ran AppKit off the main thread.
    /// Now nothing is picked, and the shortcut says why.
    @Test func panelerWhenPanelerIsFocusedAndFrontmost() {
        #expect(FrontWindow.of(focused: paneler, frontmost: paneler, own: paneler) == .paneler)
        #expect(FrontWindow.of(focused: nil, frontmost: paneler, own: paneler) == .paneler)
        #expect(FrontWindow.of(focused: 0, frontmost: paneler, own: paneler) == .paneler)
    }

    @Test func theFrontmostAppWhenAccessibilityNamesNoneOrPaneler() {
        #expect(FrontWindow.of(focused: nil, frontmost: 20, own: paneler) == .app(20))
        #expect(FrontWindow.of(focused: 0, frontmost: 20, own: paneler) == .app(20))
        #expect(FrontWindow.of(focused: paneler, frontmost: 20, own: paneler) == .app(20))
    }

    @Test func noneWhenNoAppIsInFront() {
        #expect(FrontWindow.of(focused: nil, frontmost: nil, own: paneler) == .none)
        #expect(FrontWindow.of(focused: 0, frontmost: nil, own: paneler) == .none)
    }

    /// Shortcuts, `paneler snap`/`move` and capture all return it, so it names
    /// no single command, and its hint gives the CLI's way out too.
    @Test func theMessageSaysPanelerLeavesItsOwnWindowsAlone() {
        #expect(FrontWindow.panelerInFront.code == .noWindow)
        #expect(FrontWindow.panelerInFront.message == "Paneler doesn't snap or save its own windows.")
        #expect(FrontWindow.panelerInFront.hint?.contains("--app or --window") == true)
    }
}
