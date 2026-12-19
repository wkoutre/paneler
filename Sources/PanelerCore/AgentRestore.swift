import Foundation

extension Agent {
    /// `windows.restore`: give a window Paneler snapped the frame it had
    /// before. With `grabX` and `grabY` (points from the window's top-left
    /// corner, where the pointer holds it), only the size comes back and that
    /// point stays where it is: what dragging a snapped window away does.
    /// With `held` too, the pointer is holding the window right now (a drag),
    /// so that point goes under the pointer: during a drag, Accessibility
    /// reports where the window was a few moments ago, not where it is.
    /// NOT_SNAPPED when Paneler didn't snap the window or it was resized since.
    func windowsRestore(_ input: Input) throws -> Moved {
        let window = try targetWindow(input)
        if window.fullscreen {
            throw PanelerError(.windowFullscreen, "That window is full screen.", hint: "Leave full screen first (⌃⌘F).")
        }
        if window.minimized { throw PanelerError(.windowMinimized, "That window is minimized.") }
        guard let entry = snaps.entry(window.id, now: window.frame) else {
            throw PanelerError(.notSnapped, "Paneler didn't snap that window, or it has been resized since.",
                             hint: "Restore puts back the size a window had before a position, a screen edge or a drop zone snapped it.")
        }
        let grabX = try input.double("grabX"), grabY = try input.double("grabY")
        if (grabX == nil) != (grabY == nil) {
            throw PanelerError(.badInput, "Give both grabX and grabY, or neither.")
        }
        let held = try input.bool("held") ?? false
        if held && grabX == nil {
            throw PanelerError(.badInput, "held needs grabX and grabY: the point of the window the pointer holds.")
        }
        let target: Rect
        if let grabX, let grabY {
            target = SnapMemory.restored(entry.before, now: window.frame, grab: ScreenPoint(x: grabX, y: grabY),
                                         pointer: held ? system.pointer() : nil).rounded
        } else {
            target = entry.before.rounded
        }
        if try input.bool("dryRun") ?? false {
            return Moved(window: window, placement: nil, requested: target, actual: nil, clamped: false, dryRun: true)
        }
        if held, let grabX, let grabY {
            // The pointer keeps moving while the window resizes, so where it
            // goes is read after the resize, just before the move.
            let grab = ScreenPoint(x: grabX, y: grabY)
            let offset = SnapMemory.offset(entry.before, now: window.frame, grab: grab)
            var placed = target
            let actual = try system.resizeHeld(window, w: target.w, h: target.h) {
                let p = system.pointer() ?? ScreenPoint(x: window.frame.x + grab.x, y: window.frame.y + grab.y)
                placed = Rect(x: p.x - offset.x, y: p.y - offset.y, w: target.w, h: target.h).rounded
                return ScreenPoint(x: placed.x, y: placed.y)
            }
            snaps.forget(window.id)
            return Moved(window: window, placement: nil, requested: placed, actual: actual,
                         clamped: !actual.isClose(to: placed, tolerance: 1), dryRun: false, animated: false)
        }
        // While a drag holds the window, it follows the pointer: no glide.
        let animation = grabX != nil ? nil : SnapAnimation.plan(try store.load().animation, from: window.frame, to: target,
                                                              displays: (try? system.displays()) ?? [])
        let actual = try system.setFrame(target, of: window, animation: animation)
        snaps.forget(window.id)
        return Moved(window: window, placement: nil, requested: target, actual: actual,
                     clamped: !actual.isClose(to: target, tolerance: 1), dryRun: false, animated: animation != nil)
    }
}
