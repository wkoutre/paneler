import AppKit
import PanelerCore
import SwiftUI

/// PANELER_SNAPSHOT_DIR=<folder>: draws every page of the Settings window, each
/// tour step and the capture panel, in light and dark, to PNGs there, then
/// quits. Paneler draws its own windows, so it needs no Screen Recording
/// permission. For visual review only: run with a throwaway PANELER_HOME.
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
        // The tour: every step of the first run, the list of further topics,
        // each of those topics' steps, and What's New as a Mac that had the
        // old welcome sees it (New and Updated badges).
        let met = Set(TourCondition.allCases)
        func tourShot(_ name: String, _ session: TourSession?) {
            guard let session else { return }
            shots.append((name, {
                NSHostingView(rootView: TourView(tour: actions.tour, model: model, actions: actions, fixed: session))
            }, TourLayout.window, true))
        }
        func walk(_ prefix: String, _ plan: TourPlan?) {
            guard let plan, var session = TourSession(plan) else { return }
            var i = 0
            repeat {
                tourShot("\(prefix)-\(i)", session)
                i += 1
            } while session.next()
        }
        walk("tour-welcome", Tour.plan(.welcome, seen: TourSeen(), met: met))
        for topic in TourRegistry.topics where topic.tier == .more {
            walk("tour-\(topic.id)", Tour.plan(.topic, topic: topic.id, seen: TourSeen(), met: met))
        }
        walk("tour-new", Tour.plan(.whatsNew, seen: TourSeen(steps: TourRegistry.seenBeforeTour, welcomed: true), met: met))
        shots.append(("capture", { NSHostingView(rootView: CaptureView(model: model, mode: .new, close: {})) }, .zero, true))
        let saveSteps: [(String, SaveLayoutSheet.Step)] = [("save-layout-choose", .choose), ("save-layout-update", .update("desk")), ("save-layout-new", .new)]
        for (name, step) in saveSteps {
            shots.append((name, { NSHostingView(rootView: SaveLayoutSheet(model: model, close: {}, sample: Snapshots.saveLayoutSample(step))) }, .zero, false))
        }
        shots.append(("layout-card-wide", {
            NSHostingView(rootView: LayoutCard(model: model, layout: Snapshots.saveLayoutSample(.choose).layouts[0])
                .padding(DS.Space.space8).background(DS.Palette.canvas).dsDefaults())
        }, NSSize(width: SettingsView.pageMinWidth, height: 380), false))
        shots.append(("toast", { NSHostingView(rootView: VStack(spacing: 0) {
            ToastView(text: "Saved Browser left.", status: .ok)
            ToastView(text: "Paneler doesn't snap or save its own windows. Click the window you want, then press the shortcut again.", status: .warn)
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
        shots.append(("hints", {
            // Keyboard hints over a made-up window: F typed, so labels that
            // start with F stay with it dimmed.
            let view = HintsView(frame: NSRect(x: 0, y: 0, width: 520, height: 220))
            view.mainHeight = 220
            func control(_ x: Double, _ y: Double) -> UIControl {
                UIControl(id: "\(x)/\(y)", kind: "button", role: "AXButton", label: "", frame: Rect(x: x, y: y, w: 120, h: 28), app: "Sample")
            }
            view.labels = ["FA": control(24, 24), "FS": control(200, 24), "FD": control(376, 24), "J": control(24, 90),
                           "FG": control(200, 90), "FH": control(376, 150)]
            view.typed = "F"
            return view
        }, NSSize(width: 520, height: 220), false))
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

    /// A desk with a laptop, a studio display and an ultrawide (7680x2160,
    /// the widest display Macs drive): Chrome and Messages moved since the
    /// layout was saved, Notes is new, Slack is closed. Three displays with
    /// an ultrawide is the widest row of pictures the panel and the layout
    /// cards draw, so it's the one the fit check measures.
    static let ultrawide = "Odyssey G95NC"

    static func saveLayoutSample(_ step: SaveLayoutSheet.Step) -> SaveLayoutSheet.Sample {
        let windows = [
            WindowInfo(id: 1, app: "Chrome", bundleID: "com.google.Chrome", title: "Paneler on GitHub", frame: Rect(x: 0, y: 0, w: 1280, h: 1440), desktop: 1),
            WindowInfo(id: 2, app: "Code", bundleID: "com.microsoft.VSCode", title: "paneler", frame: Rect(x: 1280, y: 0, w: 1280, h: 1440), desktop: 1),
            WindowInfo(id: 3, app: "Messages", bundleID: "com.apple.MobileSMS", title: "Messages", frame: Rect(x: 2560, y: 0, w: 756, h: 982), desktop: 1),
            WindowInfo(id: 4, app: "Notes", bundleID: "com.apple.Notes", title: "Groceries", frame: Rect(x: 3316, y: 0, w: 756, h: 982), desktop: 1),
            WindowInfo(id: 5, app: "Linear", bundleID: "com.linear", title: "Inbox", frame: Rect(x: 4072, y: 0, w: 1920, h: 2160), desktop: 1),
            WindowInfo(id: 6, app: "Ghostty", bundleID: "com.mitchellh.ghostty", title: "~", frame: Rect(x: 5992, y: 0, w: 1920, h: 2160), desktop: 1),
        ]
        let sizes = ["studio": "2560x1440", "laptop": "1512x982", ultrawide: "7680x2160"]
        func w(_ app: String, _ name: String, _ title: String, _ display: String, _ x: Double, _ width: Double, _ h: Double) -> LayoutWindow {
            LayoutWindow(app: app, appName: name, title: title, display: display, x: x, y: 0, w: width, h: h,
                         size: sizes[display], desktop: 1)
        }
        let now = [
            w("com.google.Chrome", "Chrome", "Paneler on GitHub", "studio", 0, 1280, 1440),
            w("com.microsoft.VSCode", "Code", "paneler", "studio", 1280, 1280, 1440),
            w("com.apple.MobileSMS", "Messages", "Messages", "laptop", 0, 756, 982),
            w("com.apple.Notes", "Notes", "Groceries", "laptop", 756, 756, 982),
            w("com.linear", "Linear", "Inbox", ultrawide, 0, 1920, 2160),
            w("com.mitchellh.ghostty", "Ghostty", "~", ultrawide, 1920, 1920, 2160),
        ]
        let desk = PanelerCore.Layout(id: "desk", name: "Desk", shortcut: "ctrl+opt+cmd+d", auto: true, screens: ["laptop", "studio", ultrawide], windows: now)
        let travel = PanelerCore.Layout(id: "travel", name: "Travel", shortcut: "ctrl+opt+cmd+t", screens: ["laptop"], windows: Array(now[2...3]))
        let changes = Agent.Changes(added: [Agent.Change(app: "Notes", title: "Groceries", display: "laptop")],
                                    removed: [Agent.Change(app: "Slack", title: "general", display: "studio")],
                                    moved: [Agent.Change(app: "Messages", title: "Messages", display: "laptop", from: ultrawide)],
                                    unchanged: 4)
        return SaveLayoutSheet.Sample(windows: windows, layouts: [desk, travel],
                                      preview: Agent.Saved(layout: Agent.LayoutView(desk), created: false, changes: changes, dryRun: true),
                                      step: step)
    }

    /// fit.txt: each tour step's height in the tour window, and each page's
    /// width when offered the page's width at the
    /// window's smallest size, places open, then each Save Layout step and a
    /// layout card across three displays with an ultrawide. Anything wider
    /// than its window would be laid out wider than it, centred and cut off
    /// on both sides (issue 14, and the Update window), so any "too wide"
    /// line is a bug to fix in that view's layout.
    static func writeFitReport(into folder: URL, model: Model, actions: AppActions) {
        var lines: [String] = []
        func measure<V: View>(_ name: String, _ view: V, in available: CGFloat) {
            let host = NSHostingController(rootView: view.dsDefaults())
            let width = host.sizeThatFits(in: CGSize(width: available, height: 100_000)).width
            let fits = width <= available + 0.5
            lines.append("\(name): \(Int(width.rounded())) of \(Int(available)) pt \(fits ? "fits" : "too wide")")
        }
        let page = SettingsView.pageMinWidth
        for p in Page.allCases {
            model.page = p
            measure(p.rawValue, PageContent(model: model, actions: actions)
                .padding(.horizontal, DS.Space.space8)
                .environment(\.placesExpanded, true), in: page)
        }
        measure("layout-card-wide", LayoutCard(model: model, layout: saveLayoutSample(.choose).layouts[0])
            .padding(.horizontal, DS.Space.space8), in: page)
        let steps: [(String, SaveLayoutSheet.Step)] = [("save-layout-choose", .choose), ("save-layout-update", .update("desk")), ("save-layout-new", .new)]
        for (name, step) in steps {
            measure(name, SaveLayoutSheet(model: model, close: {}, sample: saveLayoutSample(step), measuring: true), in: SaveLayoutSheet.width)
        }
        // Each tour step, with its card, in the space between the tour
        // window's header and footer, as What's New shows it (a badge and,
        // for a raised revision, the changed sentence). Taller scrolls, with
        // the command out of sight: a bug to fix in the step or its card.
        for topic in TourRegistry.topics {
            for step in topic.steps {
                let note: TourPlan.Note = step.revision > 1 ? .updated(step.changed) : .new
                let entry = TourPlan.Entry(topic: topic, step: step, note: note)
                let host = NSHostingController(rootView: TourStepContent(entry: entry) {
                    TourControlCard(step: step, model: model, tour: actions.tour, actions: actions)
                }.dsDefaults())
                let height = host.sizeThatFits(in: CGSize(width: TourLayout.window.width, height: 100_000)).height
                let fits = height <= TourLayout.stepHeight + 0.5
                lines.append("tour \(step.id): \(Int(height.rounded())) of \(Int(TourLayout.stepHeight)) pt \(fits ? "fits" : "too tall")")
            }
        }
        try? (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("fit.txt"), atomically: true, encoding: .utf8)
    }
}
