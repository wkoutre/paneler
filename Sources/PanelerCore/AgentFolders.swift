import Foundation

extension Agent {
    // MARK: - Folder jumping

    static let folderCommands = ["folders.status", "folders.set", "folders.add", "folders.remove", "folders.forget", "folders.jump"]

    var dialogs: DialogSystem { (system as? DialogSystem) ?? NoDialogs() }

    func folderCommand(_ command: String, _ input: Input) throws -> any Encodable {
        switch command {
        case "folders.status": return try foldersStatus(input)
        case "folders.set": return try changing { try foldersSet(input, &$0) }
        case "folders.add": return try changing { try foldersAdd(input, &$0) }
        case "folders.remove": return try changing { try foldersRemove(input, &$0) }
        case "folders.forget": return try foldersForget(input)
        case "folders.jump": return try foldersJump(input)
        default: throw PanelerError(.unknownCommand, "There's no command \"\(command)\".")
        }
    }

    public struct FolderView: Codable, Equatable, Sendable {
        public var path: String
        public var name: String
        /// False when it isn't on this Mac now (a drive not connected, say).
        public var exists: Bool
        /// The Finder window showing it.
        public var window: UInt32?

        init(_ path: String, window: UInt32? = nil) {
            self.path = path
            name = FolderPath.name(path)
            exists = FolderPath.isFolder(path)
            self.window = window
        }
    }

    public struct FoldersStatus: Codable, Sendable {
        public var enabled: Bool
        /// Clicking a Finder window sends the Open or Save window there.
        public var finderClick: Bool
        public var favorites: [FolderView]
        /// Where Paneler sent a window lately, newest first. On this Mac only.
        public var recent: [FolderView]
        /// Folders open in Finder windows, front first.
        public var finder: [FolderView]
        /// The Open or Save window `folders jump` would send; nil when none shows.
        public var dialog: FileDialog?
        public var notes: [String]
    }

    func foldersStatus(_ input: Input) throws -> FoldersStatus {
        let settings = try store.load().folders
        var notes: [String] = []
        var dialog: FileDialog?
        var finder: [FolderView] = []
        do {
            let windows = try dialogs.finderWindows(id: nil)
            finder = windows.compactMap { w in w.folder(name: FolderPath.name).map { FolderView(FolderPath.full($0), window: w.id) } }
            if finder.count < windows.count {
                notes.append("\(windows.count - finder.count) Finder window(s) don't show which folder they are in: a search, Recents, or an empty folder with Finder's path bar off.")
            }
            dialog = try targetDialog(input)
        } catch let e as PanelerError where e.code == .noDialog || e.code == .badInput {
            notes.append(e.message)
        } catch let e as PanelerError where e.code == .noAccessibility {
            notes.append(e.description)
        }
        return FoldersStatus(enabled: settings.isEnabled, finderClick: settings.jumpsOnFinderClick,
                             favorites: (settings.favorites ?? []).map { FolderView(FolderPath.full($0)) },
                             recent: RecentFolders.load(from: locations.local).folders.map { FolderView($0) },
                             finder: finder, dialog: dialog, notes: notes)
    }

    /// `folders.set`: `enabled` and `finderClick` (bools).
    func foldersSet(_ input: Input, _ config: inout PanelerConfig) throws -> FolderSettings {
        guard input.has("enabled") || input.has("finderClick") else {
            throw PanelerError(.badInput, "Say what to change: enabled or finder-click.",
                               hint: "e.g. `paneler folders set --enabled on`.")
        }
        // Defaults (off, and clicks on) are left out of paneler.json.
        if input.has("enabled") { config.folders.enabled = (try input.bool("enabled") ?? false) ? true : nil }
        if input.has("finderClick") { config.folders.finderClick = (try input.bool("finderClick") ?? true) ? nil : false }
        return config.folders
    }

    /// A folder that exists, as a full path.
    func existingFolder(_ text: String) throws -> String {
        let path = FolderPath.full(text)
        guard path.hasPrefix("/") else {
            throw PanelerError(.badInput, "\"\(text)\" isn't a full path.", hint: "Start it with / or ~.")
        }
        guard FolderPath.isFolder(path) else {
            throw PanelerError(.noFolder, "There's no folder at \(FolderPath.short(path)).", hint: "Check the path, or connect the drive it's on.")
        }
        return path
    }

    func foldersAdd(_ input: Input, _ config: inout PanelerConfig) throws -> FolderView {
        let path = try existingFolder(try input.requireString("path"))
        let short = FolderPath.short(path)
        var favorites = config.folders.favorites ?? []
        if !favorites.contains(short) { favorites.append(short) }
        config.folders.favorites = favorites
        return FolderView(path)
    }

    /// Works for a folder that's gone too.
    func foldersRemove(_ input: Input, _ config: inout PanelerConfig) throws -> Removed {
        let text = try input.requireString("path")
        let path = FolderPath.full(text)
        var favorites = config.folders.favorites ?? []
        guard let i = favorites.firstIndex(where: { FolderPath.full($0) == path }) else {
            throw PanelerError(.noFolder, "\(FolderPath.short(path)) isn't a favorite.", hint: "Run `paneler folders status` for your favorites.")
        }
        favorites.remove(at: i)
        config.folders.favorites = favorites.isEmpty ? nil : favorites
        return Removed(removed: FolderPath.short(path))
    }

    public struct Forgotten: Encodable { var forgotten: Int }

    /// Clears the recent folders.
    func foldersForget(_ input: Input) throws -> Forgotten {
        let recent = RecentFolders.load(from: locations.local)
        if !recent.folders.isEmpty { try RecentFolders().save(to: locations.local) }
        return Forgotten(forgotten: recent.folders.count)
    }

    public struct Jumped: Encodable {
        var folder: String
        var dialog: FileDialog
        /// The window names the folder now. False: macOS took the folder, but
        /// this window doesn't show where it is.
        var confirmed: Bool?
        var dryRun: Bool?
    }

    /// The Open or Save window meant: the named app's, else the front app's,
    /// else the only one showing.
    func targetDialog(_ input: Input) throws -> FileDialog {
        let app = try input.string("app")
        let pid = try input.int("pid").map { n in
            guard let pid = Int32(exactly: n) else { throw PanelerError(.badInput, "pid must be a process id.") }
            return pid
        }
        let found = try dialogs.fileDialogs(pid: pid, app: app)
        // An app's own windows are listed front first.
        if let d = found.first(where: \.front) ?? (Set(found.map(\.pid)).count == 1 ? found[0] : nil) { return d }
        if found.isEmpty {
            throw PanelerError(.noDialog, "No app shows an Open or Save window Paneler can use.",
                               hint: "Open one first. Some apps draw their own file window, which Paneler leaves alone.")
        }
        throw PanelerError(.badInput, "Several apps show an Open or Save window: \(found.map(\.app).joined(separator: ", ")).",
                           hint: "Pass --app.")
    }

    /// `folders.jump`: sends the Open or Save window to `path`, or to the
    /// folder of a Finder window (`finderWindow`, else the front one).
    func foldersJump(_ input: Input) throws -> Jumped {
        let dialog = try targetDialog(input)
        try ProtectedApps.refuse(dialog.bundleID, app: dialog.app)
        let folder: String
        if let path = try input.string("path"), !path.isEmpty {
            folder = try existingFolder(path)
        } else {
            let id = try input.int("finderWindow")
            if let id, id <= 0 || id > Int(UInt32.max) { throw PanelerError(.badInput, "finder-window must be a window id from `paneler folders status`.") }
            guard let window = try dialogs.finderWindows(id: id.map(UInt32.init)).first else {
                throw PanelerError(.noWindow, "Finder has no window to take a folder from.", hint: "Open a folder in Finder, or pass a path.")
            }
            guard let shown = window.folder(name: FolderPath.name) else {
                throw PanelerError(.noFolder, "Paneler can't tell which folder the Finder window “\(window.title)” shows.",
                                   hint: window.pathBar == nil ? "Choose View › Show Path Bar in Finder, then try again."
                                       : "It works for a folder on this Mac, not for a search, Recents or a tag.")
            }
            folder = try existingFolder(shown)
        }
        if try input.bool("dryRun") ?? false { return Jumped(folder: folder, dialog: dialog, dryRun: true) }
        let confirmed = try dialogs.send(dialog, to: folder)
        // Remembering is a convenience: the jump worked even if this fails.
        var recent = RecentFolders.load(from: locations.local)
        recent.add(folder)
        try? recent.save(to: locations.local)
        return Jumped(folder: folder, dialog: dialog, confirmed: confirmed)
    }
}
