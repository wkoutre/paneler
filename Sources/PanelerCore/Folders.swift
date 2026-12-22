import Foundation

/// Folder jumping: while an app shows macOS's Open or Save window, send it to
/// a folder you already have open in Finder, a favorite, or a recent one. Off
/// until you turn it on. Apps that draw their own file windows are left alone.
public struct FolderSettings: Codable, Equatable, Sendable {
    /// Nil means off.
    public var enabled: Bool?
    /// Clicking a Finder window while an Open or Save window is in front sends
    /// it to that window's folder. Nil means on.
    public var finderClick: Bool?
    /// Folders you go to often, home written as "~" so they mean the same on
    /// every Mac that shares paneler.json.
    public var favorites: [String]?

    public init(enabled: Bool? = nil, finderClick: Bool? = nil, favorites: [String]? = nil) {
        self.enabled = enabled
        self.finderClick = finderClick
        self.favorites = favorites
    }

    public var isEnabled: Bool { enabled ?? false }
    public var jumpsOnFinderClick: Bool { finderClick ?? true }
    /// Paneler watches for clicks on Finder windows.
    public var watchesClicks: Bool { isEnabled && jumpsOnFinderClick }
    /// Nothing changed from the defaults, so paneler.json leaves the key out.
    public var isDefault: Bool { enabled == nil && finderClick == nil && (favorites ?? []).isEmpty }
}

/// macOS's Open or Save window, as an app shows it now.
public struct FileDialog: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case open, save }
    public var pid: Int32
    public var app: String
    public var bundleID: String?
    public var kind: Kind
    /// Global top-left space, points.
    public var frame: Rect
    /// Its app is the one in front.
    public var front: Bool

    public init(pid: Int32, app: String, bundleID: String? = nil, kind: Kind, frame: Rect, front: Bool = false) {
        self.pid = pid
        self.app = app
        self.bundleID = bundleID
        self.kind = kind
        self.frame = frame
        self.front = front
    }
}

/// What Accessibility shows of one Finder window. Finder doesn't say which
/// folder a window shows, so `folder` works it out from these.
public struct FinderWindow: Equatable, Sendable {
    /// One step of the path bar.
    public struct Place: Equatable, Sendable {
        public var name: String
        public var path: String
        public init(_ name: String, _ path: String) {
            self.name = name
            self.path = path
        }
    }

    public var id: UInt32
    public var title: String
    /// The path bar, outermost first. Nil when it's turned off; empty when
    /// the window shows no folder (a search, Recents, a tag).
    public var pathBar: [Place]?
    /// Some of the files and folders listed: enough to tell a folder by when
    /// the path bar can't.
    public var items: [String]
    /// Column view, which lists the folders around the one shown as well.
    public var columns: Bool

    public init(id: UInt32, title: String, pathBar: [Place]? = nil, items: [String] = [], columns: Bool = false) {
        self.id = id
        self.title = title
        self.pathBar = pathBar
        self.items = items
        self.columns = columns
    }

    /// Whether `folder` needs `items`: the path bar is off, or it doesn't end
    /// at the one place named like the window.
    public var needsItems: Bool {
        guard let pathBar else { return true }
        let matches = pathBar.filter { isTitle($0.name) }
        guard let last = matches.last else { return false }
        return last != pathBar.last || (matches.count > 1 && !columns)
    }

    /// The folder the window shows, or nil when what's on screen doesn't prove
    /// it: a search, Recents, a tag, or an empty folder with the path bar
    /// turned off. Only a folder with the window's title counts, so files from
    /// many places never pass for one of their folders. `name` is what Finder
    /// calls a path.
    public func folder(name: (String) -> String) -> String? {
        // The folders the listed items are in.
        var parents: [String] = []
        for item in items {
            let parent = (FolderPath.trimmed(item) as NSString).deletingLastPathComponent
            if !parent.isEmpty, !parents.contains(parent) { parents.append(parent) }
        }
        // A window on a folder lists what is in it, and nothing from outside
        // but in columns. A tag or a search named like a folder doesn't.
        func shows(_ folder: String) -> Bool {
            let inside = folder == "/" ? "/" : folder + "/"
            return parents.contains(folder) && (columns || parents.allSatisfy { $0 == folder || $0.hasPrefix(inside) })
        }
        if let pathBar {
            // With an item selected the bar goes on to it, past the folder
            // (and past an open triangle's folder), so the title finds it.
            let matches = pathBar.filter { isTitle($0.name) }.map { FolderPath.trimmed($0.path) }
            if !needsItems { return matches.last }
            // Docs/Docs: the outer one is it when something is listed from
            // there. In columns the title follows the selection: the inner one.
            return columns ? matches.last(where: shows) : matches.first(where: shows)
        }
        let matches = parents.filter { isTitle(name($0)) || title == $0 }
        return matches.count == 1 && shows(matches[0]) ? matches[0] : nil
    }

    private func isTitle(_ name: String) -> Bool {
        name.precomposedStringWithCanonicalMapping == title.precomposedStringWithCanonicalMapping
    }
}

public enum FolderPath {
    /// The folder Finder shows as iCloud Drive.
    public static var iCloudDrive: String { full("~/Library/Mobile Documents/com~apple~CloudDocs") }

    /// Without a trailing slash, except for "/" itself.
    public static func trimmed(_ path: String) -> String {
        var p = path
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// "~/Downloads" for a folder in the home folder.
    public static func short(_ path: String, home: String = NSHomeDirectory()) -> String {
        let p = trimmed(path), h = trimmed(home)
        if p == h { return "~" }
        return p.hasPrefix(h + "/") ? "~" + p.dropFirst(h.count) : p
    }

    /// The full path of what a person or paneler.json wrote.
    public static func full(_ path: String, home: String = NSHomeDirectory()) -> String {
        if path == "~" { return trimmed(home) }
        if path.hasPrefix("~/") { return trimmed(trimmed(home) + path.dropFirst(1)) }
        return trimmed((path as NSString).standardizingPath)
    }

    public static func isFolder(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }

    /// What Finder calls it.
    public static func name(_ path: String) -> String { FileManager.default.displayName(atPath: path) }
}

/// The folders Paneler sent Open and Save windows to, newest first. On this
/// Mac only: they never sync.
public struct RecentFolders: Codable, Equatable, Sendable {
    public static let most = 8
    public var folders: [String] = []

    public init(folders: [String] = []) { self.folders = folders }

    static func file(in local: URL) -> URL { local.appendingPathComponent("recent-folders.json") }

    public static func load(from local: URL) -> RecentFolders {
        guard let data = try? Data(contentsOf: file(in: local)) else { return RecentFolders() }
        return (try? JSONDecoder().decode(RecentFolders.self, from: data)) ?? RecentFolders()
    }

    public mutating func add(_ path: String) {
        folders.removeAll { $0 == path }
        folders.insert(path, at: 0)
        if folders.count > Self.most { folders.removeLast(folders.count - Self.most) }
    }

    func save(to local: URL) throws {
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Files.writeAtomically(try Files.encoder.encode(self), to: Self.file(in: local))
    }
}

/// Open and Save windows and Finder's windows, through Accessibility. The app
/// implements it (PanelerSystem); tests use a fake.
public protocol DialogSystem: Sendable {
    /// The Open and Save windows showing: of one app, or of every app.
    func fileDialogs(pid: Int32?, app: String?) throws -> [FileDialog]
    /// Sends the window to `folder` with macOS's own Go to Folder. Never
    /// presses Open, Save or Cancel. True when the window then names the folder.
    func send(_ dialog: FileDialog, to folder: String) throws -> Bool
    /// Finder's windows, front first; only the one with `id` when given.
    func finderWindows(id: UInt32?) throws -> [FinderWindow]
}

struct NoDialogs: DialogSystem {
    func fileDialogs(pid: Int32?, app: String?) throws -> [FileDialog] { [] }
    func send(_ dialog: FileDialog, to folder: String) throws -> Bool { throw PanelerError(.notAvailable, "Folder jumping works only on a Mac.") }
    func finderWindows(id: UInt32?) throws -> [FinderWindow] { [] }
}
