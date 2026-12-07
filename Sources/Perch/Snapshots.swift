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
        var shots: [(String, () -> NSView, NSSize)] = []
        for page in Page.allCases {
            shots.append(("settings-\(page.rawValue)", {
                model.page = page
                return NSHostingView(rootView: SettingsView(model: model, actions: actions))
            }, NSSize(width: 900, height: page == .displays ? 760 : 1400)))
        }
        for step in 0..<WelcomeView.steps.count {
            shots.append(("welcome-\(step)", {
                NSHostingView(rootView: WelcomeView(model: model, actions: actions, close: {}, initialStep: step))
            }, NSSize(width: 600, height: 520)))
        }
        shots.append(("capture", { NSHostingView(rootView: CaptureView(model: model, mode: .new, close: {})) }, NSSize(width: 380, height: 460)))
        shots.append(("save-layout", { NSHostingView(rootView: SaveLayoutSheet(model: model, close: {}, sample: [
            WindowInfo(id: 1, app: "Chrome", bundleID: "com.google.Chrome", title: "Perch on GitHub", frame: Rect(x: 0, y: 0, w: 1100, h: 1000), desktop: 1),
            WindowInfo(id: 2, app: "Messages", bundleID: "com.apple.MobileSMS", title: "Messages", frame: Rect(x: 1100, y: 0, w: 500, h: 1000), desktop: 1),
            WindowInfo(id: 3, app: "Notes", bundleID: "com.apple.Notes", title: "Groceries", frame: Rect(x: 400, y: 200, w: 600, h: 500), desktop: 2),
        ])) }, NSSize(width: 560, height: 640)))
        shots.append(("presets", { NSHostingView(rootView: PresetsSheet(model: model, close: {})) }, NSSize(width: 640, height: 760)))

        var queue = [(String, NSAppearance.Name)]()
        for (name, _, _) in shots { for a in [NSAppearance.Name.aqua, .darkAqua] { queue.append((name, a)) } }
        model.checkHealth()

        func next(_ i: Int) {
            guard i < queue.count else { NSApp.terminate(nil); return }
            let (name, appearance) = queue[i]
            let (_, make, size) = shots.first { $0.0 == name }!
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: appearance)
            window.contentView = make()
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
}
