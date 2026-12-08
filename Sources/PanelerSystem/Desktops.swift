import CoreGraphics
import Foundation

/// Which Desktop (Space) each window is on, numbered from 1 on its display as
/// Mission Control numbers them. macOS has no public API for this, so it reads
/// the window server's own calls through dlsym, the way Amethyst and yabai
/// do, and answers nil wherever any of them is missing: a layout then simply
/// saves no Desktop. Read only: Paneler never moves a window between Desktops
/// (macOS 15 and later refuse that without turning off System Integrity
/// Protection).
enum Desktops {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        let found = handle.flatMap { dlsym($0, name) } ?? dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)
        return found.map { unsafeBitCast($0, to: T.self) }
    }
    private static let mainConnection = symbol("CGSMainConnectionID", MainConnection.self)
    private static let copyDisplaySpaces = symbol("CGSCopyManagedDisplaySpaces", CopyDisplaySpaces.self)
    private static let copySpacesForWindows = symbol("CGSCopySpacesForWindows", CopySpacesForWindows.self)

    /// Space id → Desktop number on its display. Full-screen spaces are left
    /// out: they aren't Desktops.
    static func numbers() -> [UInt64: Int] {
        guard let cid = mainConnection?(), let copy = copyDisplaySpaces,
              let displays = copy(cid)?.takeRetainedValue() as? [[String: Any]] else { return [:] }
        var out: [UInt64: Int] = [:]
        for display in displays {
            var n = 0
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                // type 0 is a Desktop; 4 is an app in full screen.
                guard (space["type"] as? Int) == 0, let id = (space["id64"] as? NSNumber)?.uint64Value
                        ?? (space["ManagedSpaceID"] as? NSNumber)?.uint64Value else { continue }
                n += 1
                out[id] = n
            }
        }
        return out
    }

    /// The Desktop a window is on; nil when macOS won't say, or when the
    /// window is on every Desktop.
    static func desktop(of window: UInt32, numbers: [UInt64: Int]) -> Int? {
        guard window != 0, let cid = mainConnection?(), let copy = copySpacesForWindows else { return nil }
        // 7: every kind of space the window is on.
        guard let spaces = copy(cid, 7, [NSNumber(value: window)] as CFArray)?.takeRetainedValue() as? [NSNumber],
              spaces.count == 1 else { return nil }
        return numbers[spaces[0].uint64Value]
    }
}
