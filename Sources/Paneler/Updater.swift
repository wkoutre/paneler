import AppKit
import CoreGraphics
import PanelerCore
import Sparkle

/// Sparkle, set up once. With automatic checks on it looks at the release
/// feed (SUFeedURL in Info.plist) once an hour, and verifies every update
/// against the EdDSA key in Info.plist (SUPublicEDKey) and Apple's
/// notarization. With automatic installs on (the default) it downloads the
/// update in the background, and Paneler restarts into it once nobody has
/// touched the Mac for two minutes, or when it quits. Sparkle by itself waits
/// for the quit, and a menu bar app almost never quits. Off entirely in builds
/// without an update key (local builds: the Makefile blanks it) and under
/// PANELER_HOME (tests), so a test copy never updates itself into a release.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private let controller: SPUStandardUpdaterController?
    /// Sparkle holds its delegates weakly.
    private let delegate: UpdaterDelegate

    @Published private(set) var checksAutomatically: Bool
    @Published private(set) var installsAutomatically: Bool
    /// A downloaded update waiting to install ("0.1.9"), shown in the menu
    /// and on the General page with a way to restart into it now.
    @Published private(set) var readyVersion: String?
    /// An update Sparkle found and is asking about (automatic installs off),
    /// so the menu can bring its window back.
    @Published private(set) var foundVersion: String?
    private var installNow: (() -> Void)?
    private var idleTimer: Timer?

    var isAvailable: Bool { controller != nil }

    private init() {
        let defaults = UserDefaults.standard
        let delegate = UpdaterDelegate()
        let controller = UpdatePolicy.canRun(info: Bundle.main.infoDictionary ?? [:], environment: ProcessInfo.processInfo.environment)
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: delegate, userDriverDelegate: delegate)
            : nil
        self.delegate = delegate
        self.controller = controller
        checksAutomatically = controller?.updater.automaticallyChecksForUpdates ?? UpdatePolicy.checksAutomatically(in: defaults)
        installsAutomatically = controller?.updater.automaticallyDownloadsUpdates ?? UpdatePolicy.installsAutomatically(in: defaults)
    }

    var state: UpdateState {
        UpdateState(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
                    available: isAvailable, checksAutomatically: checksAutomatically,
                    installsAutomatically: installsAutomatically, ready: readyVersion, found: foundVersion)
    }

    /// `updates.set`: the General page switches and `paneler updates set`.
    func apply(_ change: UpdateChange) throws {
        guard let updater = controller?.updater else { throw Self.notHere }
        if let on = change.checks {
            updater.automaticallyChecksForUpdates = on
            checksAutomatically = on
        }
        if let on = change.install {
            updater.automaticallyDownloadsUpdates = on
            installsAutomatically = on
            // Turned on with an update already waiting: install it at the next idle moment.
            if on, installNow != nil { startIdleTimer() }
        }
    }

    /// `updates.check`: the menu's Check for Updates… and `paneler updates check`.
    func checkNow() throws {
        guard let controller else { throw Self.notHere }
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    /// `updates.install`: Restart to Update in the menu and on the General
    /// page, and `paneler updates install`. Installs the waiting update and
    /// restarts Paneler, which registers its shortcuts again as it starts.
    func restartToUpdate() throws {
        guard isAvailable else { throw Self.notHere }
        guard let install = installNow else {
            if foundVersion != nil { try checkNow(); return }
            throw PanelerError(.notAvailable, "No update is downloaded yet.",
                             hint: "Run `paneler updates check` to look for one, then `paneler updates install`.")
        }
        // Kept until Paneler actually quits: Sparkle allows calling it again, so
        // if the restart doesn't happen the menu and the idle install still work.
        stopIdleTimer()
        install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) {
            if self.installNow != nil { self.startIdleTimer() }
        }
    }

    private static let notHere = PanelerError(
        .notAvailable, "This copy of Paneler doesn't update itself (a development build, or PANELER_HOME is set).",
        hint: "Install Paneler from its releases or with `brew install --cask wkoutre/tap/paneler`.")

    // MARK: From Sparkle (UpdaterDelegate)

    /// Downloaded, and Sparkle would install it at quit: install it once the
    /// Mac has been left alone instead.
    fileprivate func updateReady(version: String, install: @escaping () -> Void) {
        readyVersion = version
        foundVersion = nil
        installNow = install
        startIdleTimer()
    }

    fileprivate func updateFound(version: String) {
        if readyVersion == nil { foundVersion = version }
    }

    fileprivate func sessionEnded() {
        foundVersion = nil
        // Sparkle's prompt has its own "install automatically" box.
        if let updater = controller?.updater {
            if updater.automaticallyDownloadsUpdates != installsAutomatically { installsAutomatically = updater.automaticallyDownloadsUpdates }
            if updater.automaticallyChecksForUpdates != checksAutomatically { checksAutomatically = updater.automaticallyChecksForUpdates }
        }
    }

    private func startIdleTimer() {
        stopIdleTimer()
        // Runs only while an update waits, so an up to date Paneler keeps no timer.
        let timer = Timer(timeInterval: UpdatePolicy.idlePollInterval, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.installIfIdle() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func stopIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
    }

    private func installIfIdle() {
        guard installNow != nil else { return stopIdleTimer() }
        if UpdatePolicy.shouldInstallNow(idleSeconds: Self.secondsSinceInput(), installsAutomatically: installsAutomatically) {
            try? restartToUpdate()
        }
    }

    /// Seconds since the last key press, click, scroll or mouse move, from any
    /// app. Reading it needs no permission (it isn't Input Monitoring).
    private static func secondsSinceInput() -> TimeInterval {
        // ~0 is kCGAnyInputEventType, which Swift doesn't name.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
}

/// Sparkle's two delegates. Sparkle calls them on the main thread.
private final class UpdaterDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        MainActor.assumeIsolated { Updater.shared.updateReady(version: version, install: immediateInstallHandler) }
        return true  // Paneler offers it (menu, General page) and installs it when the Mac is idle
    }

    // Paneler has no Dock icon, so a prompt for a check nobody asked for opens
    // behind the app in use. The menu then offers "Update to Paneler X…".
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated { Updater.shared.updateFound(version: version) }
    }

    func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { Updater.shared.sessionEnded() }
    }
}
