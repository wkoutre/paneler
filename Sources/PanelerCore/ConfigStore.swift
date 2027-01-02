import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Where this Mac keeps its own state, and where paneler.json lives.
///
/// - Local folder: `~/Library/Application Support/Paneler`, never synced. Holds
///   local.json (this Mac's choices) and the agent socket.
/// - Settings folder: holds paneler.json. The local folder unless you pick a
///   folder your sync service syncs.
/// - `PANELER_HOME` overrides both (tests and development), so nothing ever
///   touches your real settings.
public struct Locations: Equatable, Sendable {
    public var local: URL
    public var settings: URL

    public init(local: URL, settings: URL) {
        self.local = local
        self.settings = settings
    }

    public static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment) -> Locations {
        if let home = environment["PANELER_HOME"], !home.isEmpty {
            let url = URL(fileURLWithPath: (home as NSString).expandingTildeInPath, isDirectory: true)
            let local = LocalState.load(from: url)
            return Locations(local: url, settings: local.settingsFolder.map(Locations.url) ?? url)
        }
        let local = applicationSupport.appendingPathComponent("Paneler", isDirectory: true)
        let state = LocalState.load(from: local)
        return Locations(local: local, settings: state.settingsFolder.map(Locations.url) ?? local)
    }

    /// ~/Library/Application Support, where the local folder lives.
    public static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    }

    static func url(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    public var configFile: URL { settings.appendingPathComponent("paneler.json") }
    public var socket: URL { local.appendingPathComponent("paneler.sock") }
    public var localStateFile: URL { local.appendingPathComponent("local.json") }
}

/// This Mac's own choices. Never synced.
public struct LocalState: Codable, Equatable, Sendable {
    /// Folder holding paneler.json, when it isn't the local folder.
    public var settingsFolder: String?
    /// How large Paneler's own text is (TextSize); none for the default.
    public var textSize: String?

    /// The size to draw at. One this Paneler doesn't know, saved by a newer
    /// one, counts as the default.
    public var size: TextSize { textSize.flatMap(TextSize.init(rawValue:)) ?? .standard }

    public init(settingsFolder: String? = nil, textSize: TextSize = .standard) {
        self.settingsFolder = settingsFolder
        self.textSize = textSize == .standard ? nil : textSize.rawValue
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settingsFolder = try c.decodeIfPresent(String.self, forKey: .settingsFolder)
        // A text size that isn't even a word must not cost this Mac its settings folder.
        textSize = try? c.decodeIfPresent(String.self, forKey: .textSize)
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

/// Reads and writes paneler.json. Every change loads the file fresh, applies one
/// edit, validates and writes it whole, so the file on disk is the one source
/// of truth for the app, the CLI and anyone editing it by hand.
public final class ConfigStore: @unchecked Sendable {
    public let folder: URL
    /// A folder chosen for sync. Choosing one puts a paneler.json in it, so one
    /// without the file is a drive that isn't connected or a cloud folder that
    /// hasn't arrived: an error, never an empty config to start again from.
    public let shared: Bool
    private let lock = NSLock()

    public init(folder: URL, shared: Bool = false) {
        self.folder = folder
        self.shared = shared
    }

    public var file: URL { folder.appendingPathComponent("paneler.json") }

    /// `url`, or the closest folder above it that exists: what to watch for a
    /// settings folder that isn't there to come back.
    public static func nearestExisting(_ url: URL) -> URL {
        var at = url.standardizedFileURL
        while at.path != "/", !FileManager.default.fileExists(atPath: at.path) { at.deleteLastPathComponent() }
        return at
    }

    /// Why the chosen settings folder can't be used now; nil when it can.
    public var missing: PanelerError? {
        guard shared, !FileManager.default.fileExists(atPath: file.path) else { return nil }
        let gone = !FileManager.default.fileExists(atPath: folder.path)
        return PanelerError(.settingsMissing,
                            gone ? "Paneler can't find your settings folder, \(folder.path)."
                                : "Your settings folder, \(folder.path), has no paneler.json in it.",
                            hint: "Connect its drive or let your sync service finish, and Paneler carries on by itself. "
                                + "Or choose another folder with `paneler sync folder <path>`, or go back to the settings kept on this Mac with `paneler sync reset`.")
    }

    /// The config on disk. With no file yet, an empty one on this Mac's own
    /// folder, and an error on a shared one.
    public func load() throws -> PanelerConfig {
        if let missing { throw missing }
        guard FileManager.default.fileExists(atPath: file.path) else { return PanelerConfig() }
        try checkSafety()
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            throw PanelerError(.ioFailed, "Couldn't read \(file.path): \(error.localizedDescription)")
        }
        return try ConfigStore.decode(data)
    }

    public static func decode(_ data: Data) throws -> PanelerConfig {
        do {
            return try JSONDecoder().decode(PanelerConfig.self, from: data)
        } catch let DecodingError.dataCorrupted(ctx) {
            throw PanelerError(.badConfig, "paneler.json isn't valid JSON: \(ctx.debugDescription) \(underlying(ctx))",
                             hint: "Run `paneler config check`.")
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw PanelerError(.badConfig, "paneler.json: \(path(ctx)) is missing \"\(key.stringValue)\".")
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw PanelerError(.badConfig, "paneler.json: \(path(ctx)): \(ctx.debugDescription)")
        } catch let DecodingError.valueNotFound(_, ctx) {
            throw PanelerError(.badConfig, "paneler.json: \(path(ctx)) is empty.")
        } catch {
            throw PanelerError(.badConfig, "paneler.json couldn't be read: \(error)")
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
    public func save(_ config: PanelerConfig) throws {
        try Validation.require(config)
        var out = config
        out.schema = out.schema ?? PanelerConfig.schemaURL
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Files.writeAtomically(try Files.encoder.encode(out), to: file)
        } catch let e as PanelerError {
            throw e
        } catch {
            throw PanelerError(.ioFailed, "Couldn't write \(file.path): \(error.localizedDescription)")
        }
    }

    /// Loads, applies `edit`, validates and saves, as one step.
    @discardableResult
    public func update<T>(_ edit: (inout PanelerConfig) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        var config = try load()
        let wasFine = !Validation.check(config).contains { $0.severity == .error }
        let result = try edit(&config)
        // With a file that was fine, what's wrong is this change, not paneler.json.
        let errors = wasFine ? Validation.check(config).filter { $0.severity == .error } : []
        if !errors.isEmpty {
            throw PanelerError(.badInput, errors.map(\.message).joined(separator: "\n"), hint: "Nothing was changed.")
        }
        try save(config)
        return result
    }

    /// Refuses a paneler.json someone else owns or others can write: whoever can
    /// change it decides which keys move your windows.
    public func checkSafety() throws {
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        guard let attrs else { return }
        if let owner = (attrs[.ownerAccountID] as? NSNumber)?.uint32Value, owner != getuid() {
            throw PanelerError(.unsafeConfig, "\(file.path) belongs to another user, so Paneler won't use it.")
        }
        if let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue, perms & 0o022 != 0 {
            throw PanelerError(.unsafeConfig, "Other users can change \(file.path), so Paneler won't use it.",
                             hint: "Run: chmod 600 '\(file.path)'")
        }
    }

    /// Puts `other`'s file here, as it is, in place of the one here now. One
    /// with other contents is kept beside it first; returns where.
    func replace(from other: ConfigStore) throws -> URL? {
        let config = try other.load()
        do {
            let data = try Data(contentsOf: other.file)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var kept: URL?
            if FileManager.default.fileExists(atPath: file.path), (try? load()) != config {
                var n = 1
                var old = folder.appendingPathComponent("paneler-before-reset.json")
                while FileManager.default.fileExists(atPath: old.path) {
                    n += 1
                    old = folder.appendingPathComponent("paneler-before-reset-\(n).json")
                }
                try Files.writeAtomically(try Data(contentsOf: file), to: old)
                kept = old
            }
            try Files.writeAtomically(data, to: file)
            return kept
        } catch let e as PanelerError {
            throw e
        } catch {
            throw PanelerError(.ioFailed, "Couldn't copy \(other.file.path) to \(file.path): \(error.localizedDescription)")
        }
    }

    /// Copies a sync service left beside paneler.json after two Macs saved it at
    /// once (Dropbox "conflicted copy", Google Drive "paneler (1).json", iCloud "paneler 2.json").
    public func conflictCopies() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter(ConfigStore.isConflictCopy).sorted()
    }

    public static func isConflictCopy(_ name: String) -> Bool {
        guard name != "paneler.json", name.hasPrefix("paneler"), name.hasSuffix(".json") else { return false }
        let middle = name.dropFirst("paneler".count).dropLast(".json".count)
        guard let first = middle.first, first == " " || first == "(" || first == "_" || first == "-" else { return false }
        let lower = middle.lowercased()
        if lower.contains("conflict") { return true }
        // "paneler (1)", "paneler 2", "paneler-2", "paneler_2"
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
            throw PanelerError(.ioFailed, "Couldn't write \(tmp.path).")
        }
        if rename(tmp.path, url.path) != 0 {
            let err = String(cString: strerror(errno))
            try? FileManager.default.removeItem(at: tmp)
            throw PanelerError(.ioFailed, "Couldn't save \(url.path): \(err)")
        }
    }
}
