import Foundation
import Testing
@testable import PanelerCore

/// Open at login keeps Paneler running through a launchd agent; a copy
/// launchd didn't start hands over to the one it watches.
@Suite struct KeepAliveTests {
    let exe = "/Applications/Paneler.app/Contents/MacOS/Paneler"

    func decide(_ env: [String: String] = [:], enabled: Bool = true, program: String?) -> KeepAlive.Decision {
        KeepAlive.decide(environment: env, agentEnabled: enabled, jobProgram: program, executable: exe)
    }

    @Test func aCopyLaunchdStartedRuns() {
        #expect(decide(["XPC_SERVICE_NAME": KeepAlive.label], program: exe) == .run)
        #expect(KeepAlive.isWatched(environment: ["XPC_SERVICE_NAME": KeepAlive.label]))
        // Another launchd job (Terminal's shell, an app opened by Finder) isn't ours.
        #expect(!KeepAlive.isWatched(environment: ["XPC_SERVICE_NAME": "application.com.apple.Terminal.123"]))
    }

    @Test func aCopyOpenedByHandHandsOverWhileTheAgentIsOn() {
        #expect(decide(["XPC_SERVICE_NAME": "application.com.wkoutre.perch.1.2"], program: exe) == .handOff)
        #expect(decide(program: exe) == .handOff)
        // The same file by another spelling.
        #expect(decide(program: "/Applications/./Paneler.app/Contents/MacOS/Paneler") == .handOff)
    }

    @Test func nothingWatchesPanelerSoItRuns() {
        #expect(decide(enabled: false, program: exe) == .run)
        #expect(decide(program: nil) == .run)
    }

    @Test func anotherCopysAgentOrATestRunNeverHandsOver() {
        #expect(decide(program: "/Users/n/paneler/dist/Paneler.app/Contents/MacOS/Paneler") == .run)
        #expect(decide(["PANELER_HOME": "/tmp/x"], program: exe) == .run)
        #expect(decide(["PANELER_HOME": ""], program: exe) == .handOff)
    }

    @Test func readsTheProgramFromLaunchctlPrint() {
        let print = """
        gui/501/com.wkoutre.perch.keepalive = {
        \tactive count = 1
        \tpath = /Applications/Paneler.app/Contents/Library/LaunchAgents/com.wkoutre.perch.keepalive.plist
        \ttype = LaunchAgent
        \tstate = running

        \tprogram = /Applications/Paneler.app/Contents/MacOS/Paneler
        \targuments = {
        \t\t/Applications/Paneler.app/Contents/MacOS/Paneler
        \t}
        }
        """
        #expect(KeepAlive.program(fromPrint: print) == exe)
        #expect(KeepAlive.program(fromPrint: "Could not find service") == nil)
        // ServiceManagement jobs name the app by bundle id, or the program
        // relative to it: neither says which copy, so neither counts.
        // What macOS 27.2.1 prints for an agent registered with SMAppService
        // (a probe app, 2026-12-19): no path, and the same for every copy.
        let submitted = """
        gui/501/com.example.kaprobe.agent = {
        \tpath = (submitted by smd.19849)
        \ttype = Submitted
        \tmanaged_by = com.apple.xpc.ServiceManagement
        \tstate = running

        \tprogram identifier = Contents/MacOS/KAProbe (mode: 2)
        \tparent bundle identifier = com.example.kaprobe
        \tparent bundle version = 1
        \tenvironment = {
        \t\tXPC_SERVICE_NAME => com.example.kaprobe.agent
        \t}
        \tpid = 59817
        }
        """
        #expect(KeepAlive.program(fromPrint: submitted) == nil)
        #expect(KeepAlive.program(fromPrint: "\tprogram = Contents/MacOS/Paneler") == nil)
    }

    /// The agent's plist in the repo is what `make build` puts in the app.
    @Test func theAgentReopensOnlyAfterAnUncleanExit() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("packaging/launchd").appendingPathComponent(KeepAlive.plistName)
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as! [String: Any]
        #expect(plist["Label"] as? String == KeepAlive.label)
        #expect(plist["BundleProgram"] as? String == "Contents/MacOS/Paneler")
        #expect((plist["KeepAlive"] as? [String: Any])?["SuccessfulExit"] as? Bool == false)
        #expect(plist["LimitLoadToSessionType"] as? String == "Aqua")
        #expect(plist["AssociatedBundleIdentifiers"] as? [String] == ["com.wkoutre.perch"])
        // RunAtLoad comes with SuccessfulExit; launchd refuses no extra keys.
        #expect(plist["RunAtLoad"] == nil)

        let makefile = try String(contentsOf: root.appendingPathComponent("Makefile"), encoding: .utf8)
        #expect(makefile.contains("$(CONTENTS)/Library/LaunchAgents"))
        #expect(makefile.contains("packaging/launchd/\(KeepAlive.plistName)"))
        #expect(KeepAlive.bundlePath == "Contents/Library/LaunchAgents/com.wkoutre.perch.keepalive.plist")
    }

    @Test func loginStatusSaysWhetherPanelerReopens() {
        let home = tempHome()
        let watched = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": home.path]),
                            host: FakeHost(keep: KeepAliveState(reopensIfItQuits: true, watched: true)))
        let r = call(watched, "login.status")["data"] as! [String: Any]
        #expect(r["openAtLogin"] as? Bool == true)
        #expect(r["reopensIfItQuits"] as? Bool == true)
        #expect(r["watched"] as? Bool == true)
        // Without the app nothing can tell: the keys are left out.
        let bare = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": home.path]), host: FakeHost())
        #expect((call(bare, "login.status")["data"] as! [String: Any])["reopensIfItQuits"] == nil)
    }

    @Test func doctorWarnsWhenTheRunningCopyIsntTheWatchedOne() {
        func login(_ keep: KeepAliveState?) -> [String: Any] {
            let home = tempHome()
            let a = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": home.path]),
                          host: FakeHost(keep: keep))
            try! a.store.save(Fixture.config())
            let checks = (call(a, "doctor")["data"] as! [String: Any])["checks"] as! [[String: Any]]
            return checks.first { $0["id"] as? String == "login" }!
        }
        #expect(login(KeepAliveState(reopensIfItQuits: true, watched: true))["status"] as? String == "ok")
        #expect((login(KeepAliveState(reopensIfItQuits: true, watched: true))["summary"] as? String)?.contains("opens again by itself") == true)
        let unwatched = login(KeepAliveState(reopensIfItQuits: true, watched: false))
        #expect(unwatched["status"] as? String == "warn")
        #expect(unwatched["fix"] as? String == "Quit Paneler and open it again.")
        #expect(login(nil)["status"] as? String == "ok")
    }
}
