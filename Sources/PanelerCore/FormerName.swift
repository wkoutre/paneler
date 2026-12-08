import Foundation

/// Paneler was called Perch up to 0.1.16. The first Paneler to start on a Mac
/// that ran Perch carries its state over once, so nothing has to be set up
/// again: the settings folder, perch.json and the `perch` command link.
/// Each step runs only when the Perch copy exists and the Paneler one doesn't,
/// so running it again changes nothing.
public enum FormerName {
    public static let app = "Perch.app"
    public static let folder = "Perch"
    public static let configFile = "perch.json"
    public static let socket = "perch.sock"
    public static let command = "perch"

    /// Moves `<applicationSupport>/Perch` to `<applicationSupport>/Paneler`,
    /// then renames perch.json to paneler.json in the settings folder (the
    /// local folder, or the sync folder local.json names). Returns one line per
    /// change, for the log.
    @discardableResult
    public static func migrate(applicationSupport base: URL) -> [String] {
        let fm = FileManager.default
        var done: [String] = []
        let old = base.appendingPathComponent(folder, isDirectory: true)
        let new = base.appendingPathComponent("Paneler", isDirectory: true)
        if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
            do {
                try fm.moveItem(at: old, to: new)
                done.append("Moved \(old.path) to \(new.path).")
            } catch {
                done.append("Couldn't move \(old.path) to \(new.path): \(error.localizedDescription)")
                return done
            }
        }
        // The old app's socket; Paneler listens on paneler.sock.
        try? fm.removeItem(at: new.appendingPathComponent(socket))

        var state = LocalState.load(from: new)
        if let chosen = state.settingsFolder,
           Locations.url(chosen).standardizedFileURL.path == old.standardizedFileURL.path {
            // Someone pointed the settings folder at the old local folder itself.
            state.settingsFolder = new.path
            if (try? state.save(to: new)) != nil { done.append("Settings folder is now \(new.path).") }
        }
        let settings = state.settingsFolder.map(Locations.url) ?? new
        let oldConfig = settings.appendingPathComponent(configFile)
        let newConfig = settings.appendingPathComponent("paneler.json")
        if fm.fileExists(atPath: oldConfig.path), !fm.fileExists(atPath: newConfig.path) {
            do {
                try fm.moveItem(at: oldConfig, to: newConfig)
                done.append("Renamed \(oldConfig.path) to paneler.json.")
            } catch {
                done.append("Couldn't rename \(oldConfig.path): \(error.localizedDescription)")
            }
        }
        return done
    }

    /// Replaces a `perch` link in `bin` that points at a Perch.app's command
    /// with a `paneler` link to `helper`. Anything else called perch there
    /// (another program) is left alone. Returns true when it changed something.
    @discardableResult
    public static func migrateCommand(bin: URL, helper: URL) -> Bool {
        let fm = FileManager.default
        let old = bin.appendingPathComponent(command)
        guard let dest = try? fm.destinationOfSymbolicLink(atPath: old.path),
              dest.hasSuffix(".app/Contents/Helpers/\(command)") else { return false }
        try? fm.removeItem(at: old)
        let new = bin.appendingPathComponent("paneler")
        if (try? fm.attributesOfItem(atPath: new.path)) == nil {
            try? fm.createSymbolicLink(at: new, withDestinationURL: helper)
        }
        return true
    }
}
