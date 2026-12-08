import AppKit
import PanelerCore

/// Renames a Perch.app (an install from before the rename, updated in place by
/// Sparkle) to Paneler.app beside it. The bundle id is unchanged, so the
/// Accessibility permission, the login item and the settings stay with it.
enum FormerAppName {
    /// True when it renamed this copy and started the renamed one, so this one
    /// should quit without doing anything else.
    @MainActor
    static func renameAndRelaunch() -> Bool {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        guard current.lastPathComponent == FormerName.app else { return false }
        let renamed = current.deletingLastPathComponent().appendingPathComponent("Paneler.app")
        guard !fm.fileExists(atPath: renamed.path) else { return false }
        do {
            try fm.moveItem(at: current, to: renamed)
        } catch {
            NSLog("Paneler: couldn't rename %@ to Paneler.app: %@", current.path, error.localizedDescription)
            return false
        }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: renamed, configuration: config) { _, error in
            if let error { NSLog("Paneler: couldn't open %@: %@", renamed.path, error.localizedDescription) }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }
}
