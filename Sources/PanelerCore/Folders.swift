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
    public var id: UInt32
    public var title: String
    /// The path bar's folders, outermost first. Empty when it's turned off.
    public var pathBar: [String]
    /// Files and folders listed in the window.
    public var items: [String]
    /// The ones selected.
    public var selected: [String]

    public init(id: UInt32, title: String, pathBar: [String] = [], items: [String] = [], selected: [String] = []) {
        self.id = id
        self.title = title
        self.pathBar = pathBar
        self.items = items
        self.selected = selected
    }

    /// The folder the window shows, or nil when what's on screen doesn't prove
    /// it: a search, Recents, or an empty folder with the path bar turned off.
    /// A candidate counts only when it carries the window's title, so a list
    /// of files from many places never passes for one of their folders.
    /// `name` is what Finder calls a path ("Macintosh HD" for "/").
    public func folder(name: (String) -> String) -> String? {
        func titled(_ path: String) -> Bool {
            // Finder can show the whole path as the title.
            title == path || name(path).precomposedStringWithCanonicalMapping == title.precomposedStringWithCanonicalMapping
        }
        // The path bar ends in the selected item when there is one.
        var bar = pathBar.map(FolderPath.trimmed)
        let chosen = Set(selected.map(FolderPath.trimmed))
        if let last = bar.last, chosen.contains(last) { bar.removeLast() }
        if let last = bar.last, titled(last) { return last }
        // The folder the listed items are in. In column view the columns are
        // different folders, and in list view an open triangle lists a folder
        // inside; the title picks the one the window shows.
        var parents: [String] = []
        for item in items.map(FolderPath.trimmed) {
            let parent = (item as NSString).deletingLastPathComponent
            if !parent.isEmpty, !parents.contains(parent) { parents.append(parent) }
        }
        let matches = parents.filter(titled)
        // Two folders of the same name: nothing on screen says which.
        return matches.count == 1 ? matches[0] : nil
    }
}

public enum FolderPath {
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
