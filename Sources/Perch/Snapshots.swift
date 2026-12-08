import AppKit
import PerchCore
import SwiftUI

/// PERCH_SNAPSHOT_DIR=<folder>: draws every page of the Settings window, each
/// welcome step and the capture panel, in light and dark, to PNGs there, then
/// quits. Perch draws its own windows, so it needs no Screen Recording
/// permission. For visual review only: run with a throwaway PERCH_HOME.
@MainActor
enum Snapshots {
    static func run(into folder: URL, model: Model, actions: AppActions) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // size .zero: the view's own size. titled: false for sheets, which
        // have no title bar of their own.
        var shots: [(name: String, make: () -> NSView, size: NSSize, titled: Bool)] = []
        // At the window's smallest width (the size it opens at), with every
        // position's places open, so a page too wide for it shows here.
        for page in Page.allCases {
            shots.append(("settings-\(page.rawValue)", {
                model.page = page
                return NSHostingView(rootView: SettingsView(model: model, actions: actions).environment(\.placesExpanded, true))
            }, NSSize(width: SettingsView.minSize.width, height: 900), true))
        }
        for step in 0..<WelcomeView.steps.count {
            shots.append(("welcome-\(step)", {
                NSHostingView(rootView: WelcomeView(model: model, actions: actions, close: {}, initialStep: step))
            }, WelcomeView.size, true))
        }
        shots.append(("capture", { NSHostingView(rootView: CaptureView(model: model, mode: .new, close: {})) }, .zero, true))
        shots.append(("save-layout", { NSHostingView(rootView: SaveLayoutSheet(model: model, close: {}, sample: [
            WindowInfo(id: 1, app: "Chrome", bundleID: "com.google.Chrome", title: "Perch on GitHub", frame: Rect(x: 0, y: 0, w: 1100, h: 1000), desktop: 1),
            WindowInfo(id: 2, app: "Messages", bundleID: "com.apple.MobileSMS", title: "Messages", frame: Rect(x: 1100, y: 0, w: 500, h: 1000), desktop: 1),
            WindowInfo(id: 3, app: "Notes", bundleID: "com.apple.Notes", title: "Groceries", frame: Rect(x: 400, y: 200, w: 600, h: 500), desktop: 2),
        ])) }, .zero, false))
        shots.append(("toast", { NSHostingView(rootView: VStack(spacing: 0) {
            ToastView(text: "Saved Browser left.", status: .ok)
            ToastView(text: "Perch doesn't snap or save its own windows. Click the window you want, then press the shortcut again.", status: .warn)
        }.background(DS.Palette.canvas)) }, NSSize(width: 520, height: 220), false))
        shots.append(("drop-zones", {
            // Two zones while dragging with Shift held, the pointer over Chat.
            let state = DropOverlayState()
            state.display = Rect(x: 0, y: 0, w: 1200, h: 750)
            state.zones = [ShownZone(position: "browser", name: "Browser", rect: Rect(x: 0, y: 25, w: 780, h: 725)),
                           ShownZone(position: "chat", name: "Chat", rect: Rect(x: 780, y: 25, w: 420, h: 725))]
            state.hit = ZoneHit(kind: .zone, edge: nil, position: "chat", name: "Chat", displayID: 1,
                                target: Rect(x: 780, y: 25, w: 420, h: 725))
            return NSHostingView(rootView: DropOverlayView(state: state).background(DS.Palette.canvas))
        }, NSSize(width: 1200, height: 750), false))
        shots.append(("drop-edge", {
            let state = DropOverlayState()
            state.display = Rect(x: 0, y: 0, w: 1200, h: 750)
            state.hit = ZoneHit(kind: .edge, edge: .left, position: "left-half", name: "Left Half", displayID: 1,
                                target: Rect(x: 0, y: 25, w: 600, h: 725))
            return NSHostingView(rootView: DropOverlayView(state: state).background(DS.Palette.canvas))
        }, NSSize(width: 1200, height: 750), false))
        shots.append(("presets", { NSHostingView(rootView: PresetsSheet(model: model, close: {})) }, PresetsSheet.size, false))

        var queue = [(String, NSAppearance.Name)]()
        for shot in shots { for a in [NSAppearance.Name.aqua, .darkAqua] { queue.append((shot.name, a)) } }
        model.checkHealth()

        func next(_ i: Int) {
            guard i < queue.count else {
                writeFitReport(into: folder, model: model, actions: actions)
                NSApp.terminate(nil)
                return
            }
            let (name, appearance) = queue[i]
            let shot = shots.first { $0.name == name }!
            let view = shot.make()
            let size = shot.size == .zero ? view.fittingSize : shot.size
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: shot.titled ? [.titled, .fullSizeContentView] : [.borderless],
                                  backing: .buffered, defer: false)
            // Not titlebarAppearsTransparent, although the real windows are:
            // with .titled + .fullSizeContentView + a transparent title bar,
            // cacheDisplay draws nothing for a SwiftUI ScrollView or anything
            // behind it (measured on macOS 26), so every Settings page came
            // out blank. The layout is the same either way.
            window.appearance = NSAppearance(named: appearance)
            window.contentView = view
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderFrontRegardless()
            // Let SwiftUI lay out and the model answer before drawing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let suffix = appearance == .darkAqua ? "dark" : "light"
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: folder.appendingPathComponent("\(name)-\(suffix).png"))
                }
                window.orderOut(nil)
                next(i + 1)
            }
        }
        next(0)
    }

    /// fit.txt: each page's width when offered the page's width at the
    /// window's smallest size, places open. A page wider than that would be
    /// laid out wider than the window (issue 14), so any "too wide" line is a
    /// bug to fix in that page's layout.
    static func writeFitReport(into folder: URL, model: Model, actions: AppActions) {
        let available = SettingsView.pageMinWidth
        var lines: [String] = []
        for page in Page.allCases {
            model.page = page
            let host = NSHostingController(rootView: PageContent(model: model, actions: actions)
                .padding(.horizontal, DS.Space.space8)
                .environment(\.placesExpanded, true)
                .dsDefaults())
            let width = host.sizeThatFits(in: CGSize(width: available, height: 100_000)).width
            let fits = width <= available + 0.5
            lines.append("\(page.rawValue): \(Int(width.rounded())) of \(Int(available)) pt \(fits ? "fits" : "too wide")")
        }
        try? (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("fit.txt"), atomically: true, encoding: .utf8)
    }
}
