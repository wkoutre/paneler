import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Where this Mac keeps its own state, and where perch.json lives.
///
/// - Local folder: `~/Library/Application Support/Perch`, never synced. Holds
///   local.json (this Mac's choices) and the agent socket.
/// - Settings folder: holds perch.json. The local folder unless you pick a
///   folder your sync service syncs.
/// - `PERCH_HOME` overrides both (tests and development), so nothing ever
///   touches your real settings.
public struct Locations: Equatable, Sendable {
    public var local: URL
    public var settings: URL

    public init(local: URL, settings: URL) {
        self.local = local
        self.settings = settings
    }

    public static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment) -> Locations {
        if let home = environment["PERCH_HOME"], !home.isEmpty {
            let url = URL(fileURLWithPath: (home as NSString).expandingTildeInPath, isDirectory: true)
            let local = LocalState.load(from: url)
            return Locations(local: url, settings: local.settingsFolder.map(Locations.url) ?? url)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let local = base.appendingPathComponent("Perch", isDirectory: true)
        let state = LocalState.load(from: local)
        return Locations(local: local, settings: state.settingsFolder.map(Locations.url) ?? local)
    }

    static func url(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    public var configFile: URL { settings.appendingPathComponent("perch.json") }
    public var socket: URL { local.appendingPathComponent("perch.sock") }
    public var localStateFile: URL { local.appendingPathComponent("local.json") }
}

/// This Mac's own choices. Never synced.
public struct LocalState: Codable, Equatable, Sendable {
    /// Folder holding perch.json, when it isn't the local folder.
    public var settingsFolder: String?

    public init(settingsFolder: String? = nil) {
        self.settingsFolder = settingsFolder
    }

    public static func load(from localFolder: URL) -> LocalState {
        let file = localFolder.appendingPathComponent("local.json")
        guard let data = try? Data(contentsOf: file) else { return LocalState() }
        return (try? JSONDecoder().decode(LocalState.self, from: data)) ?? LocalState()
    }

    public func save(to localFolder: URL) throws {
        try FileManager.default.createDirectory(at: localFolder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try Files.writeAtomically(try Files.encoder.encode(self), to: localFolder.appendingPathComponent("local.json"))
    }
}

/// Reads and writes perch.json. Every change loads the file fresh, applies one
/// edit, validates and writes it whole, so the file on disk is the one source
/// of truth for the app, the CLI and anyone editing it by hand.
public final class ConfigStore: @unchecked Sendable {
    public let folder: URL
    private let lock = NSLock()

    public init(folder: URL) {
        self.folder = folder
    }

    public var file: URL { folder.appendingPathComponent("perch.json") }

    /// The config on disk; an empty one when there's no file yet.
    public func load() throws -> PerchConfig {
        guard FileManager.default.fileExists(atPath: file.path) else { return PerchConfig() }
        try checkSafety()
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            throw PerchError(.ioFailed, "Couldn't read \(file.path): \(error.localizedDescription)")
        }
        return try ConfigStore.decode(data)
    }

    public static func decode(_ data: Data) throws -> PerchConfig {
        do {
            return try JSONDecoder().decode(PerchConfig.self, from: data)
        } catch let DecodingError.dataCorrupted(ctx) {
            throw PerchError(.badConfig, "perch.json isn't valid JSON: \(ctx.debugDescription) \(underlying(ctx))",
                             hint: "Run `perch config check`.")
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw PerchError(.badConfig, "perch.json: \(path(ctx)) is missing \"\(key.stringValue)\".")
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw PerchError(.badConfig, "perch.json: \(path(ctx)): \(ctx.debugDescription)")
        } catch let DecodingError.valueNotFound(_, ctx) {
            throw PerchError(.badConfig, "perch.json: \(path(ctx)) is empty.")
        } catch {
            throw PerchError(.badConfig, "perch.json couldn't be read: \(error)")
        }
    }

    private static func path(_ ctx: DecodingError.Context) -> String {
        let p = ctx.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
        return p.isEmpty ? "the top level" : String(p.drop(while: { $0 == "." }))
    }

    private static func underlying(_ ctx: DecodingError.Context) -> String {
        guard let e = ctx.underlyingError as NSError? else { return "" }
        return (e.userInfo[NSDebugDescriptionErrorKey] as? String) ?? ""
    }

    /// Validates and writes the whole file atomically, readable only by you.
    public func save(_ config: PerchConfig) throws {
        try Validation.require(config)
        var out = config
        out.schema = out.schema ?? PerchConfig.schemaURL
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Files.writeAtomically(try Files.encoder.encode(out), to: file)
        } catch let e as PerchError {
            throw e
        } catch {
            throw PerchError(.ioFailed, "Couldn't write \(file.path): \(error.localizedDescription)")
        }
    }

    /// Loads, applies `edit`, validates and saves, as one step.
    @discardableResult
    public func update<T>(_ edit: (inout PerchConfig) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        var config = try load()
        let result = try edit(&config)
        try save(config)
        return result
    }

    /// Refuses a perch.json someone else owns or others can write: whoever can
    /// change it decides which keys move your windows.
    public func checkSafety() throws {
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        guard let attrs else { return }
        if let owner = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value, owner != getuid() {
            throw PerchError(.unsafeConfig, "\(file.path) belongs to another user, so Perch won't use it.")
        }
        if let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue, perms & 0o022 != 0 {
            throw PerchError(.unsafeConfig, "Other users can change \(file.path), so Perch won't use it.",
                             hint: "Run: chmod 600 '\(file.path)'")
        }
    }

    /// Copies a sync service left beside perch.json after two Macs saved it at
    /// once (Dropbox "conflicted copy", Google Drive "perch (1).json", iCloud "perch 2.json").
    public func conflictCopies() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter(ConfigStore.isConflictCopy).sorted()
    }

    public static func isConflictCopy(_ name: String) -> Bool {
        guard name != "perch.json", name.hasPrefix("perch"), name.hasSuffix(".json") else { return false }
        let middle = name.dropFirst("perch".count).dropLast(".json".count)
        guard let first = middle.first, first == " " || first == "(" || first == "_" || first == "-" else { return false }
        let lower = middle.lowercased()
        if lower.contains("conflict") { return true }
        // "perch (1)", "perch 2", "perch-2", "perch_2"
        let digits = lower.trimmingCharacters(in: CharacterSet(charactersIn: " ()_-"))
        return !digits.isEmpty && digits.allSatisfy(\.isNumber)
    }
}

enum Files {
    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    /// Temp file in the same folder, then rename: a sync service or a reader
    /// never sees half a file.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        var bytes = data
        if bytes.last != UInt8(ascii: "\n") { bytes.append(UInt8(ascii: "\n")) }
        guard FileManager.default.createFile(atPath: tmp.path, contents: bytes, attributes: [.posixPermissions: 0o600]) else {
            throw PerchError(.ioFailed, "Couldn't write \(tmp.path).")
        }
        if rename(tmp.path, url.path) != 0 {
            let err = String(cString: strerror(errno))
            try? FileManager.default.removeItem(at: tmp)
            throw PerchError(.ioFailed, "Couldn't save \(url.path): \(err)")
        }
    }
}
