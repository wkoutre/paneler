import Foundation

/// Paneler reopens by itself when it quits unexpectedly (a crash, `kill -9`).
///
/// Open at login is a launch agent inside the app
/// (Contents/Library/LaunchAgents/com.wkoutre.perch.keepalive.plist, registered
/// with SMAppService) with `KeepAlive` → `SuccessfulExit: false`: launchd
/// starts Paneler when you log in and starts it again whenever it ends
/// without a clean exit. Quitting it from the menu, `paneler`'s own restarts,
/// an update and a plain `kill` (SIGTERM, which Paneler turns into a normal
/// quit) all exit cleanly, so it stays quit.
///
/// launchd only watches the copy it started. When you open Paneler yourself
/// (Finder, Spotlight, an update's relaunch) while the agent is on, that copy
/// asks launchd to start its watched copy and quits before it does anything
/// else (`KeepAlive.decide`).
public enum KeepAlive {
    /// The launch agent's label, also the file name of its plist in the app.
    public static let label = "com.wkoutre.perch.keepalive"
    public static let plistName = label + ".plist"
    /// Where the plist sits inside Paneler.app.
    public static let bundlePath = "Contents/Library/LaunchAgents/" + plistName

    /// What a copy of Paneler does as it starts.
    public enum Decision: Equatable, Sendable {
        /// Carry on: launchd started this copy, or nothing watches Paneler.
        case run
        /// Ask launchd to start the watched copy, then quit.
        case handOff
    }

    /// - Parameters:
    ///   - environment: this process's environment. launchd sets
    ///     XPC_SERVICE_NAME to the label for the copy it starts; a test run
    ///     (PANELER_HOME) never hands off.
    ///   - agentEnabled: the launch agent is registered (Open at login is on).
    ///   - jobProgram: the program launchd would start: a `program = ` line
    ///     in `launchctl print`, else the path the watched copy saved when it
    ///     last started; nil when neither is known.
    ///   - executable: this copy's own executable.
    public static func decide(environment: [String: String], agentEnabled: Bool, jobProgram: String?, executable: String) -> Decision {
        if environment["XPC_SERVICE_NAME"] == label { return .run }
        if !(environment["PANELER_HOME"] ?? "").isEmpty { return .run }
        guard agentEnabled, let jobProgram else { return .run }
        // The agent belongs to another copy of Paneler (a development build
        // next to the installed app): starting that one would swap apps.
        guard standardized(jobProgram) == standardized(executable) else { return .run }
        return .handOff
    }

    /// Whether launchd started this copy (and so starts it again if it dies).
    public static func isWatched(environment: [String: String]) -> Bool {
        environment["XPC_SERVICE_NAME"] == label
    }

    /// The program in `launchctl print gui/<uid>/<label>`'s answer, when it
    /// names one by its full path.
    public static func program(fromPrint text: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("program = ") else { continue }
            let path = String(t.dropFirst("program = ".count)).trimmingCharacters(in: .whitespaces)
            // A ServiceManagement agent may name its program relative to
            // its app (Contents/MacOS/Paneler), which says nothing about
            // which copy: only a full path counts.
            if path.hasPrefix("/") { return path }
        }
        return nil
    }

    static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }
}

/// Whether launchd keeps Paneler running, for `login.status` and `doctor`.
public struct KeepAliveState: Codable, Equatable, Sendable {
    /// launchd starts Paneler again if it quits unexpectedly (Open at login is on).
    public var reopensIfItQuits: Bool
    /// The running copy is the one launchd watches. False for a copy launchd
    /// can't start in its place (a development build, a test run).
    public var watched: Bool

    public init(reopensIfItQuits: Bool, watched: Bool) {
        self.reopensIfItQuits = reopensIfItQuits
        self.watched = watched
    }
}
