import Foundation

/// The frame each window had before Paneler snapped it, so dragging a snapped
/// window away (or `paneler windows restore`) gives it back its old size.
///
/// A window counts as snapped while its size is still the one Paneler gave
/// it. Snapping it again while it's snapped keeps the first frame, so left
/// half, then right half, then a drag away still restores the size it had
/// before any of them. Resize it yourself and it's no longer snapped. Kept in
/// memory only: window ids don't outlive a window or a restart.
public final class SnapMemory: @unchecked Sendable {
    public struct Entry: Equatable, Sendable {
        /// The frame before Paneler first snapped it.
        public var before: Rect
        /// The frame Paneler last gave it (what the app actually kept).
        public var placed: Rect
    }

    /// Windows remembered at most; the oldest go first.
    public static let limit = 200
    /// Points of slack when telling whether a window still has the size Paneler gave it.
    public static let tolerance = 2.0

    private var entries: [UInt32: Entry] = [:]
    private var order: [UInt32] = []
    private let lock = NSLock()

    public init() {}

    /// Paneler moved `window` (whose frame was `from`) and it landed at `to`.
    public func snapped(_ window: UInt32, from: Rect, to: Rect) {
        guard window != 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        var before = from
        if let old = entries[window], SnapMemory.sameSize(old.placed, from) { before = old.before }
        // A move that didn't change the size has nothing to put back.
        if SnapMemory.sameSize(before, to) {
            remove(window)
            return
        }
        if entries[window] == nil { order.append(window) }
        entries[window] = Entry(before: before, placed: to)
        while order.count > SnapMemory.limit { entries[order.removeFirst()] = nil }
    }

    /// What `window` had before it was snapped, while its size (`now`) is still
    /// the one Paneler gave it. Otherwise nil, and it's forgotten.
    public func entry(_ window: UInt32, now: Rect) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        guard let e = entries[window] else { return nil }
        guard SnapMemory.sameSize(e.placed, now) else {
            remove(window)
            return nil
        }
        return e
    }

    /// Paneler snapped `window` and hasn't forgotten it (its size isn't checked).
    /// Cheap, so a drag of a window Paneler never snapped asks Accessibility nothing.
    public func has(_ window: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[window] != nil
    }

    public func forget(_ window: UInt32) {
        lock.lock()
        defer { lock.unlock() }
        remove(window)
    }

    private func remove(_ window: UInt32) {
        guard entries.removeValue(forKey: window) != nil else { return }
        order.removeAll { $0 == window }
    }

    static func sameSize(_ a: Rect, _ b: Rect) -> Bool {
        abs(a.w - b.w) <= tolerance && abs(a.h - b.h) <= tolerance
    }

    /// The frame that gives a window of frame `now` the size of `before`
    /// while the point held at `grab` (points from its top-left corner, where
    /// the pointer is during a drag) keeps its place on screen: the same share
    /// across, and the same distance down unless the restored window is shorter.
    /// `pointer` is where that point is on screen now; without it, it's where
    /// `now` puts it.
    public static func restored(_ before: Rect, now: Rect, grab: ScreenPoint, pointer: ScreenPoint? = nil) -> Rect {
        let held = pointer ?? ScreenPoint(x: now.x + grab.x, y: now.y + grab.y)
        let o = offset(before, now: now, grab: grab)
        return Rect(x: held.x - o.x, y: held.y - o.y, w: before.w, h: before.h)
    }

    /// Where the held point is in the restored window, from its top-left.
    public static func offset(_ before: Rect, now: Rect, grab: ScreenPoint) -> ScreenPoint {
        let share = now.w > 0 ? min(max(grab.x / now.w, 0), 1) : 0.5
        let down = min(max(grab.y, 0), max(before.h - 1, 0))
        return ScreenPoint(x: (share * before.w).rounded(), y: down.rounded())
    }
}
