import Foundation
import Testing
@testable import PanelerCore

/// A host that answers like the app would.
struct FakeHost: AgentHost {
    var problems: [String: String] = [:]
    var login = true
    var keep: KeepAliveState? = nil
    var link: CommandLink? = CommandLink(path: "/Users/n/.local/bin/paneler", target: "/Applications/Paneler.app/Contents/Helpers/paneler",
                                         current: true, onPath: true)
    var version: String { "1.0" }
    func shortcutProblems() -> [String: String] { problems }
    func preview(_ placement: Placement) throws {}
    func configChanged() {}
    func openAtLogin(_ set: Bool?) throws -> Bool { login }
    func keepAlive() -> KeepAliveState? { keep }
    func installCommand(shellPath: String?) throws -> InstalledCommand { InstalledCommand(path: "", target: "", onPath: nil) }
    func commandLink(shellPath: String?) -> CommandLink? { link }
}

private func doctor(_ system: FakeSystem = FakeSystem(), host: FakeHost = FakeHost(), config: PanelerConfig? = Fixture.config(),
                    setup: (URL) -> Void = { _ in }) -> [String: Any] {
    let home = tempHome()
    let a = Agent(system: system, locations: Locations.resolve(environment: ["PANELER_HOME": home.path]), host: host)
    if let config { try! a.store.save(config) }
    setup(home)
    return call(a, "doctor", ["path": .string("/usr/bin:/Users/n/.local/bin")])
}

private func checks(_ out: [String: Any], _ id: String) -> [[String: Any]] {
    let data = out["data"] as! [String: Any]
    return (data["checks"] as! [[String: Any]]).filter { $0["id"] as? String == id }
}

private func status(_ out: [String: Any], _ id: String) -> [String] {
    checks(out, id).map { $0["status"] as! String }
}

@Suite struct DoctorTests {
    @Test func healthySetupIsAllOK() {
        var config = Fixture.config()
        config.positions[1].fallback = .scale
        let out = doctor(config: config)
        let data = out["data"] as! [String: Any]
        #expect(data["ok"] as? Bool == true)
        let all = data["checks"] as! [[String: Any]]
        #expect(Set(all.map { $0["id"] as! String }) ==
                ["accessibility", "config", "validation", "shortcuts", "displays", "frames", "zones", "sync", "login", "command"])
        #expect(all.allSatisfy { $0["status"] as? String == "ok" }, "\(all)")
    }

    @Test func noAccessibilityFails() {
        let s = FakeSystem()
        s.trusted = false
        let out = doctor(s)
        #expect((out["data"] as! [String: Any])["ok"] as? Bool == false)
        #expect(status(out, "accessibility") == ["fail"])
        #expect((checks(out, "accessibility")[0]["fix"] as! String).contains("Accessibility"))
    }

    @Test func unreadableConfigFailsAndStops() {
        let out = doctor { home in try! Data("{ not json".utf8).write(to: home.appendingPathComponent("paneler.json")) }
        #expect(status(out, "config") == ["fail"])
        #expect(checks(out, "frames").isEmpty)
        #expect((out["data"] as! [String: Any])["ok"] as? Bool == false)
    }

    @Test func shortcutThatDidNotRegisterWarns() {
        let out = doctor(host: FakeHost(problems: ["chat": "Another app uses ctrl+opt+cmd+2."]))
        #expect(status(out, "shortcuts") == ["warn"])
        #expect((checks(out, "shortcuts")[0]["summary"] as! String).contains("chat: Another app"))
        #expect((out["data"] as! [String: Any])["ok"] as? Bool == true)
    }

    @Test func unnamedDisplayWarnsWithItsId() {
        let out = doctor(FakeSystem(displays: [Fixture.laptop, Fixture.studio, Fixture.twinA]))
        #expect(status(out, "displays") == ["warn"])
        #expect(checks(out, "displays")[0]["command"] as? String == "paneler displays name 3 --as <key>")
    }

    @Test func positionWithNoFrameOnAConnectedDisplayWarns() {
        // Chat has a studio frame only and no fallback; the laptop is connected and named.
        let gaps = checks(doctor(), "frames")
        #expect(gaps.count == 1)
        #expect(gaps[0]["status"] as? String == "warn")
        #expect(gaps[0]["command"] as? String == "paneler positions capture chat")
    }

    @Test func scaleFallbackCoversTheGap() {
        var config = Fixture.config()
        config.positions[1].fallback = .scale
        #expect(status(doctor(config: config), "frames") == ["ok"])
    }

    @Test func pinnedPositionIsOnlyCheckedOnItsDisplay() {
        var config = Fixture.config()
        config.positions[1].display = "studio"
        #expect(status(doctor(config: config), "frames") == ["ok"])
    }

    @Test func syncConflictCopyWarns() {
        let out = doctor { home in
            try! Data("{}".utf8).write(to: home.appendingPathComponent("paneler (conflicted copy).json"))
        }
        #expect(status(out, "sync") == ["warn"])
    }

    @Test func loginOffWarns() {
        #expect(status(doctor(host: FakeHost(login: false)), "login") == ["warn"])
    }

    @Test func commandStates() {
        let missing = CommandLink(path: "/p", target: nil, current: false, onPath: true)
        let stale = CommandLink(path: "/p", target: "/Old/Paneler.app/Contents/Helpers/paneler", current: false, onPath: true)
        let offPath = CommandLink(path: "/p", target: "/x", current: true, onPath: false)
        #expect(status(doctor(host: FakeHost(link: missing)), "command") == ["warn"])
        #expect(status(doctor(host: FakeHost(link: stale)), "command") == ["warn"])
        #expect(checks(doctor(host: FakeHost(link: offPath)), "command")[0]["fix"] as? String != nil)
        #expect(checks(doctor(host: FakeHost(link: nil)), "command").isEmpty)
    }

    @Test func withoutTheAppLoginAndCommandAreLeftOut() {
        let home = tempHome()
        let a = Agent(system: FakeSystem(), locations: Locations.resolve(environment: ["PANELER_HOME": home.path]))
        try! a.store.save(Fixture.config())
        let out = call(a, "doctor")
        #expect(checks(out, "login").isEmpty)
        #expect(checks(out, "command").isEmpty)
    }
}
