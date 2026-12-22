import Foundation

/// Tells "there is none" from "the app was too slow to say". Every
/// Accessibility read waits only a moment for its app, and one that isn't
/// answered comes back empty, like one with nothing to show. A read made of
/// many counts those here and is done again, until one is answered in full.
public final class SlowAnswers: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    public init() {}

    public func add() {
        lock.lock(); defer { lock.unlock() }
        count += 1
    }

    var seen: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    /// What `read` gives once nothing in it went unanswered and `enough` says
    /// it will do; nil when `seconds` pass first.
    public func settled<T>(within seconds: TimeInterval, _ read: () throws -> T, enough: (T) -> Bool = { _ in true }) rethrows -> T? {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            let before = seen
            let value = try read()
            if seen == before, enough(value) { return value }
            Thread.sleep(forTimeInterval: 0.03)
        } while Date() < deadline
        return nil
    }
}
