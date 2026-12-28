import AppKit
import PanelerCore

/// Calls back when paneler.json changes on disk: saved by Paneler, edited by you
/// or an agent, or brought in by a sync service. Watches the folder (an atomic
/// save renames a new file into place) and the file itself (an editor that
/// writes in place), and waits a moment so a burst of writes is one change.
/// While the folder isn't there (its drive isn't connected), watches the
/// closest folder above it, to notice it coming back. A drive mounts over its
/// folder without a file event, so mounting is listened for too.
final class ConfigWatcher {
    private let folder: URL
    private let fileName: String
    private let onChange: () -> Void
    private var sources: [DispatchSourceFileSystemObject] = []
    private var pending: DispatchWorkItem?
    private var wasThere = true
    private var mounted: NSObjectProtocol?
    private let queue = DispatchQueue(label: "paneler.config-watcher")

    init(folder: URL, fileName: String = "paneler.json", onChange: @escaping () -> Void) {
        self.folder = folder
        self.fileName = fileName
        self.onChange = onChange
    }

    func start() {
        mounted = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { [weak self] in self?.changed() }
        }
        queue.async {
            self.wasThere = FileManager.default.fileExists(atPath: self.folder.path)
            self.watch()
        }
    }

    func stop() {
        if let mounted { NSWorkspace.shared.notificationCenter.removeObserver(mounted) }
        mounted = nil
        queue.sync {
            sources.forEach { $0.cancel() }
            sources = []
            pending?.cancel()
        }
    }

    private func watch() {
        sources.forEach { $0.cancel() }
        sources = []
        // Look again after opening: a folder made in between sends no event.
        var target: URL
        repeat {
            sources.forEach { $0.cancel() }
            target = ConfigStore.nearestExisting(folder)
            sources = [source(target.path, [.write, .rename, .delete, .revoke])].compactMap { $0 }
            // A folder further up that moves away takes this one with it.
            var above = target
            while above.path != "/" {
                above.deleteLastPathComponent()
                if let s = source(above.path, [.rename, .delete, .revoke]) { sources.append(s) }
            }
        } while ConfigStore.nearestExisting(folder) != target
        if let s = source(folder.appendingPathComponent(fileName).path, [.write, .extend, .rename, .delete, .attrib]) { sources.append(s) }
    }

    private func source(_ path: String, _ mask: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: queue)
        s.setEventHandler { [weak self] in self?.changed() }
        s.setCancelHandler { close(fd) }
        s.resume()
        return s
    }

    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // The file may have been replaced: watch the new one.
            self.watch()
            // Other changes beside a missing folder aren't about paneler.json.
            let there = FileManager.default.fileExists(atPath: self.folder.path)
            defer { self.wasThere = there }
            if there || self.wasThere { DispatchQueue.main.async { self.onChange() } }
        }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}
