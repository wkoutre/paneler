import Foundation

/// Calls back when paneler.json changes on disk: saved by Paneler, edited by you
/// or an agent, or brought in by a sync service. Watches the folder (an atomic
/// save renames a new file into place) and the file itself (an editor that
/// writes in place), and waits a moment so a burst of writes is one change.
final class ConfigWatcher {
    private let folder: URL
    private let fileName: String
    private let onChange: () -> Void
    private var sources: [DispatchSourceFileSystemObject] = []
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "paneler.config-watcher")

    init(folder: URL, fileName: String = "paneler.json", onChange: @escaping () -> Void) {
        self.folder = folder
        self.fileName = fileName
        self.onChange = onChange
    }

    func start() {
        queue.async { self.watch() }
    }

    func stop() {
        queue.sync {
            sources.forEach { $0.cancel() }
            sources = []
            pending?.cancel()
        }
    }

    private func watch() {
        sources.forEach { $0.cancel() }
        sources = []
        if let s = source(folder.path, [.write, .rename, .delete]) { sources.append(s) }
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
            DispatchQueue.main.async { self.onChange() }
        }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}
