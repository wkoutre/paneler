import Foundation

/// How Paneler keeps itself up to date. Sparkle does the work (it checks the
/// release feed, downloads in the background, and checks every update against
/// the EdDSA key in Info.plist and Apple's notarization); these are the rules
/// around it, kept here so they're tested on Linux too.
public enum UpdatePolicy {
    /// Sparkle's own settings keys: the app, the CLI and Sparkle read the same values.
    public static let checksKey = "SUEnableAutomaticChecks"
    public static let installKey = "SUAutomaticallyUpdate"

    /// How often Sparkle looks, in seconds (SUScheduledCheckInterval in
    /// Info.plist). An hour is the shortest Sparkle allows; releases ship
    /// several times a day, so a daily look left a Mac up to a day behind.
    public static let checkInterval: TimeInterval = 3600

    /// How long nobody has to touch the keyboard, mouse or trackpad before a
    /// downloaded update installs and Paneler restarts into it. Sparkle on its
    /// own installs only when the app quits, and a menu bar app almost never
    /// quits. Shortcuts stop for the second the restart takes, so it waits
    /// for a moment nobody is using them.
    public static let idleBeforeInstall: TimeInterval = 120

    /// How often to look at the idle time while an update waits.
    public static let idlePollInterval: TimeInterval = 30

    /// Both on unless turned off (Info.plist turns them on too).
    public static func checksAutomatically(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: checksKey) as? Bool ?? true
    }

    public static func installsAutomatically(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: installKey) as? Bool ?? true
    }

    /// Whether a downloaded update should install now: only once the Mac has
    /// been left alone for `idleBeforeInstall`. Quitting Paneler installs it too.
    public static func shouldInstallNow(idleSeconds: TimeInterval, installsAutomatically: Bool) -> Bool {
        installsAutomatically && idleSeconds.isFinite && idleSeconds >= idleBeforeInstall
    }

    /// The updater runs only in a build that carries an update key and an
    /// https feed (the Makefile blanks the key in local builds), and never
    /// under PANELER_HOME, so a test copy never updates itself into a release.
    public static func canRun(info: [String: Any], environment: [String: String]) -> Bool {
        if let home = environment["PANELER_HOME"], !home.isEmpty { return false }
        guard let key = info["SUPublicEDKey"] as? String, let data = Data(base64Encoded: key), data.count == 32 else { return false }
        guard let feed = info["SUFeedURL"] as? String, let url = URL(string: feed), url.scheme == "https" else { return false }
        return true
    }
}

/// What `paneler updates status` answers.
public struct UpdateState: Encodable, Equatable, Sendable {
    public var version: String
    /// This copy updates itself (a release build, not under PANELER_HOME).
    public var available: Bool
    /// Looks for a new version once an hour.
    public var checksAutomatically: Bool
    /// Downloads it in the background and restarts into it once the Mac has
    /// been idle two minutes, or at quit.
    public var installsAutomatically: Bool
    /// A downloaded version waiting to install, if any.
    public var ready: String?
    /// A version Sparkle found and is asking about (installs off).
    public var found: String?

    public init(version: String, available: Bool, checksAutomatically: Bool, installsAutomatically: Bool,
                ready: String? = nil, found: String? = nil) {
        self.version = version
        self.available = available
        self.checksAutomatically = checksAutomatically
        self.installsAutomatically = installsAutomatically
        self.ready = ready
        self.found = found
    }
}

/// A change `paneler updates set` asks for; nil leaves that setting alone.
public struct UpdateChange: Equatable, Sendable {
    public var checks: Bool?
    public var install: Bool?
    public init(checks: Bool? = nil, install: Bool? = nil) {
        self.checks = checks
        self.install = install
    }
}

/// What the updater can be asked to do now.
public enum UpdateAction: String, Sendable {
    /// Look for a new version now (Sparkle shows what it finds).
    case check
    /// Install the downloaded update and restart Paneler.
    case install
}

extension Agent {
    func updatesSet(_ input: Input) throws -> UpdateState {
        let change = UpdateChange(checks: try input.bool("checks"), install: try input.bool("install"))
        guard change.checks != nil || change.install != nil else {
            throw PanelerError(.badInput, "Say what to change: checks, install, or both.",
                             hint: "Run `paneler updates set --install on` or `paneler updates set --checks on`.")
        }
        return try host.updateSettings(change)
    }
}
