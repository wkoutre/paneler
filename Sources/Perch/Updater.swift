import AppKit
import Sparkle

/// Sparkle, set up once. It checks the release feed (SUFeedURL in Info.plist)
/// on Sparkle's schedule, verifies every update against the EdDSA key in
/// Info.plist (SUPublicEDKey) and Apple's notarization, and installs it in
/// the background. Off in builds without an update key (local builds: the
/// Makefile blanks it) and under PERCH_HOME (tests), so a test copy never
/// updates itself into a release.
@MainActor
final class Updater {
    static let shared = Updater()
    private let controller: SPUStandardUpdaterController?

    var isAvailable: Bool { controller != nil }

    private init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let testing = ProcessInfo.processInfo.environment["PERCH_HOME"] != nil
        controller = key.isEmpty || testing
            ? nil
            : SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func checkNow() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}
