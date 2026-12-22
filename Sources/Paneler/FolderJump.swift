import AppKit
import Combine
import PanelerCore

/// Folder jumping by clicking: while an app shows an Open or Save window, a
/// click on a Finder window sends that window to the Finder window's folder,
/// through the same `folders.jump` command the CLI runs.
///
/// Like DragSnap it listens with a global NSEvent monitor: listen-only, no
/// Input Monitoring permission, and only while folder jumping is on.
@MainActor
final class FolderJump {
    private let model: Model
    private var monitor: Any?
    private var observer: NSObjectProtocol?
    private var watching: AnyCancellable?
    /// The app in front, since when, and the one before it. A click on Finder
    /// brings Finder forward, often before the click is handled here, so the
    /// app the person came from is told by time.
    private var front: (pid: pid_t, since: TimeInterval) = (0, 0)
    private var before: pid_t = 0
    private var click: Click?

    private struct Click {
        var at: CGPoint
        /// The Finder window clicked.
        var window: CGWindowID
        /// The app that was in front.
        var app: pid_t
    }

    init(model: Model) {
        self.model = model
        watching = model.$config.map(\.folders.watchesClicks).removeDuplicates().sink { [weak self] on in
            MainActor.assumeIsolated { on ? self?.start() : self?.stop() }
        }
    }

    private func start() {
        guard monitor == nil else { return }
        front = (NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, 0)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            MainActor.assumeIsolated { self?.activated(pid) }
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        monitor = nil
        observer = nil
        click = nil
    }

    private func activated(_ pid: pid_t) {
        guard pid != front.pid else { return }
        before = front.pid
        front = (pid, ProcessInfo.processInfo.systemUptime)
    }

    private func handle(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            click = nil
            // ⌘-click and the like do something else in Finder.
            guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return }
            let app = front.since <= event.timestamp ? front.pid : before
            // Already in Finder: the person is using it, not picking a folder.
            guard app != 0, app != finder, app != ProcessInfo.processInfo.processIdentifier else { return }
            let p = DragSnap.location(event)
            guard let w = DragSnap.window(at: p), w.owner == finder else { return }
            click = Click(at: p, window: w.id, app: app)
        } else if let c = click {
            click = nil
            // Dragging a file into the dialog, or the window out of the way.
            let p = DragSnap.location(event)
            guard hypot(p.x - c.at.x, p.y - c.at.y) < 4 else { return }
            model.jumpToFinderWindow(c.window, from: c.app)
        }
    }
}

/// Your folders as a menu over the Open or Save window: open in Finder,
/// favorites, recent. From the choose-folder shortcut and the menu bar menu.
@MainActor
final class FolderMenu: NSObject {
    private var picked: ((String) -> Void)?

    func show(_ status: Agent.FoldersStatus, over dialog: FileDialog, pick: @escaping (String) -> Void) {
        let menu = NSMenu()
        var shown: Set<String> = []
        for (title, folders) in [("Open in Finder", status.finder), ("Favorites", status.favorites), ("Recent", status.recent)] {
            // Each folder once, where it is first listed.
            let rows = folders.filter { $0.exists && shown.insert($0.path).inserted }
            guard !rows.isEmpty else { continue }
            menu.addItem(.sectionHeader(title: title))
            let names = Dictionary(grouping: rows, by: \.name)
            for f in rows {
                let parent = FolderPath.short((f.path as NSString).deletingLastPathComponent)
                let i = NSMenuItem(title: names[f.name]!.count > 1 ? "\(f.name) (\(parent))" : f.name, action: #selector(choose(_:)), keyEquivalent: "")
                i.target = self
                i.representedObject = f.path
                i.toolTip = FolderPath.short(f.path)
                // Not the folder's own icon: reading it can wait on a slow drive.
                i.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
                menu.addItem(i)
            }
        }
        if shown.isEmpty {
            let none = NSMenuItem(title: "Open a folder in Finder, or add a favorite in Settings › Folders", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        picked = pick
        let f = Coordinates.cocoa(fromTopLeft: dialog.frame, mainHeight: CGDisplayBounds(CGMainDisplayID()).height)
        let at = NSPoint(x: f.x + f.w / 2 - menu.size.width / 2, y: f.y + f.h - 48)
        // From the run loop, not a main queue block: the menu holds its caller
        // until it closes, and the main queue would stand still meanwhile.
        RunLoop.main.perform {
            MainActor.assumeIsolated { _ = menu.popUp(positioning: nil, at: at, in: nil) }
        }
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        picked?(path)
    }
}
