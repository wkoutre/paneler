import Foundation
import Testing
@testable import PanelerCore

/// A host whose updater records what it was asked.
final class UpdatingHost: AgentHost, @unchecked Sendable {
    var state = UpdateState(version: "0.1.9", available: true, checksAutomatically: true, installsAutomatically: true)
    var changes: [UpdateChange] = []
    var actions: [UpdateAction] = []
    var version: String { state.version }
    func shortcutProblems() -> [String: String] { [:] }
    func preview(_ placement: Placement) throws {}
    func configChanged() {}
    func openAtLogin(_ set: Bool?) throws -> Bool { true }
    func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
    func updateSettings(_ change: UpdateChange?) throws -> UpdateState {
        if let change {
            changes.append(change)
            if let c = change.checks { state.checksAutomatically = c }
            if let i = change.install { state.installsAutomatically = i }
        }
        return state
    }
    func updateNow(_ action: UpdateAction) throws -> UpdateState {
        actions.append(action)
        return state
    }
}

private func agent(_ host: AgentHost) -> Agent {
    Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": tempHome().path]), host: host)
}

@Suite struct UpdatesTests {
    @Test func installsOnlyAfterTwoIdleMinutes() {
        #expect(!UpdatePolicy.shouldInstallNow(idleSeconds: 0, installsAutomatically: true))
        #expect(!UpdatePolicy.shouldInstallNow(idleSeconds: 119, installsAutomatically: true))
        #expect(UpdatePolicy.shouldInstallNow(idleSeconds: 120, installsAutomatically: true))
        #expect(UpdatePolicy.shouldInstallNow(idleSeconds: 4000, installsAutomatically: true))
        #expect(!UpdatePolicy.shouldInstallNow(idleSeconds: .nan, installsAutomatically: true))
        #expect(!UpdatePolicy.shouldInstallNow(idleSeconds: .infinity, installsAutomatically: true))
        // Turned off: never by itself, only from the menu, Settings or `paneler updates install`.
        #expect(!UpdatePolicy.shouldInstallNow(idleSeconds: 4000, installsAutomatically: false))
    }

    @Test func checksHourlyAndInfoPlistSaysTheSame() throws {
        #expect(UpdatePolicy.checkInterval == 3600)
        // The shipped Info.plist is what Sparkle reads: it must match the policy.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["SUScheduledCheckInterval"] as? Int == Int(UpdatePolicy.checkInterval))
        #expect(plist["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(plist["SUAutomaticallyUpdate"] as? Bool == true)
        #expect(plist["SUAllowsAutomaticUpdates"] as? Bool == true)
        #expect(UpdatePolicy.canRun(info: plist, environment: [:]))
    }

    @Test func runsOnlyInReleaseBuildsOutsideTests() {
        let info: [String: Any] = ["SUPublicEDKey": "3e+b6cO76+KP3HU3tE4cDSO3Xjd+mvF87cyQCWLFvdU=",
                                   "SUFeedURL": "https://github.com/wkoutre/paneler/releases/latest/download/appcast.xml"]
        #expect(UpdatePolicy.canRun(info: info, environment: [:]))
        #expect(!UpdatePolicy.canRun(info: info, environment: ["PANELER_HOME": "/tmp/x"]))
        var blank = info
        blank["SUPublicEDKey"] = ""
        #expect(!UpdatePolicy.canRun(info: blank, environment: [:]))
        var http = info
        http["SUFeedURL"] = "http://example.com/appcast.xml"
        #expect(!UpdatePolicy.canRun(info: http, environment: [:]))
    }

    @Test func settingsDefaultToOn() throws {
        let d = try #require(UserDefaults(suiteName: "paneler-updates-\(UUID().uuidString)"))
        #expect(UpdatePolicy.checksAutomatically(in: d))
        #expect(UpdatePolicy.installsAutomatically(in: d))
        d.set(false, forKey: UpdatePolicy.installKey)
        #expect(!UpdatePolicy.installsAutomatically(in: d))
        #expect(UpdatePolicy.checksAutomatically(in: d))
    }

    @Test func commandsReachTheUpdater() throws {
        let host = UpdatingHost()
        let a = agent(host)
        var r = call(a, "updates.status")
        #expect(r["ok"] as? Bool == true)
        let data = try #require(r["data"] as? [String: Any])
        #expect(data["version"] as? String == "0.1.9")
        #expect(data["installsAutomatically"] as? Bool == true)
        #expect(host.changes.isEmpty)

        r = call(a, "updates.set", ["install": .bool(false)])
        #expect((r["data"] as? [String: Any])?["installsAutomatically"] as? Bool == false)
        #expect(host.changes == [UpdateChange(install: false)])

        r = call(a, "updates.set", ["checks": .bool(true), "install": .bool(true)])
        #expect(host.changes.last == UpdateChange(checks: true, install: true))

        _ = call(a, "updates.check")
        _ = call(a, "updates.install")
        #expect(host.actions == [.check, .install])
    }

    @Test func setWithNothingToChangeIsRefused() {
        let host = UpdatingHost()
        let r = call(agent(host), "updates.set")
        #expect((r["error"] as? [String: Any])?["code"] as? String == "BAD_INPUT")
        #expect(host.changes.isEmpty)
    }

    @Test func withoutTheAppUpdatesSaySo() {
        let r = call(agent(NoHost()), "updates.status")
        let error = r["error"] as? [String: Any]
        #expect(error?["code"] as? String == "NOT_AVAILABLE")
        #expect((error?["hint"] as? String)?.contains("paneler updates status") == true)
    }
}
