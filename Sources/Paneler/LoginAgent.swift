import AppKit
import Foundation
import PanelerCore
import ServiceManagement

/// Open at login, which also keeps Paneler running: the launch agent in
/// Contents/Library/LaunchAgents (see `KeepAlive` for how it works).
enum LoginAgent {
    static var service: SMAppService { SMAppService.agent(plistName: KeepAlive.plistName) }

    /// Open at login is on: the agent, or (until `migrate` runs) the plain
    /// login item Paneler 0.1.28 and older registered.
    static var isOn: Bool { service.status == .enabled || SMAppService.mainApp.status == .enabled }

    static var isTestRun: Bool { !(ProcessInfo.processInfo.environment["PANELER_HOME"] ?? "").isEmpty }

    /// Turns Open at login on or off.
    static func set(_ on: Bool) throws {
        if on {
            try service.register()
            // The old plain login item would open a second, unwatched copy.
            if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        } else {
            try? SMAppService.mainApp.unregister()
            if service.status != .notRegistered { try service.unregister() }
        }
    }

    /// A Mac that had the plain login item gets the agent instead, once.
    /// Never in a test run (PANELER_HOME), which must not touch login items.
    static func migrate() {
        guard !isTestRun, SMAppService.mainApp.status == .enabled, service.status != .enabled else { return }
        do {
            try service.register()
            try? SMAppService.mainApp.unregister()
            NSLog("Paneler: Open at login now uses the launch agent %@", KeepAlive.label)
        } catch {
            NSLog("Paneler: couldn't switch Open at login to the launch agent: %@", "\(error)")
        }
    }

    static var state: KeepAliveState {
        KeepAliveState(reopensIfItQuits: service.status == .enabled,
                       watched: KeepAlive.isWatched(environment: ProcessInfo.processInfo.environment))
    }

    /// At launch, before anything else: when launchd watches Paneler but didn't
    /// start this copy, start the watched copy and say so (the caller quits).
    static func handOff() -> Bool {
        migrate()
        let env = ProcessInfo.processInfo.environment
        guard !KeepAlive.isWatched(environment: env), !isTestRun, service.status == .enabled,
              let executable = Bundle.main.executablePath else { return false }
        let target = "gui/\(getuid())/\(KeepAlive.label)"
        let program = launchctl(["print", target]).flatMap { KeepAlive.program(fromPrint: $0.output) }
        guard KeepAlive.decide(environment: env, agentEnabled: true, jobProgram: program, executable: executable) == .handOff else {
            return false
        }
        // Not running (it quit cleanly, or this copy just registered it): start it.
        guard let kick = launchctl(["kickstart", target]), kick.status == 0 else {
            NSLog("Paneler: launchctl kickstart %@ failed; running unwatched", target)
            return false
        }
        NSLog("Paneler: handed over to the copy launchd watches (%@)", target)
        return true
    }

    private static func launchctl(_ args: [String]) -> (status: Int32, output: String)? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// A plain `kill` (SIGTERM) is a request to quit, so Paneler quits
    /// cleanly and launchd leaves it quit. Crashes and `kill -9` still end it
    /// uncleanly, and launchd opens it again.
    @MainActor static func quitOnSIGTERM() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.resume()
        sigterm = source
    }
    @MainActor private static var sigterm: DispatchSourceSignal?
}
