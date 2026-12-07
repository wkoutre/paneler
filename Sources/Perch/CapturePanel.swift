import AppKit
import PerchCore
import SwiftUI

/// "New Position…" and "Set From a Window…": a small panel that floats over
/// every app without taking focus from it, and shows, live, exactly which
/// window it will save and where that window is. Click the window you want,
/// move it, then press Save.
@MainActor
final class CapturePanel {
    enum Mode: Equatable {
        case new
        /// A place for an existing position; `append` adds another place
        /// for pressing the shortcut again.
        case place(position: String, append: Bool)
    }

    private var panel: NSPanel?

    func show(model: Model, mode: Mode) {
        close()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 420),
                            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.title = mode == .new ? "New Position" : "Set a Place"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: CaptureView(model: model, mode: mode) { [weak self] in self?.close() })
        if let screen = NSScreen.main {
            let v = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: v.maxX - 400, y: v.maxY - 20))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

struct CaptureView: View {
    @ObservedObject var model: Model
    let mode: CapturePanel.Mode
    let close: () -> Void

    @State private var window: WindowInfo?
    @State private var name = ""
    @State private var shortcut: String?
    @State private var recording = false
    @State private var error: String?
    @State private var timer: Timer?

    var positionName: String {
        if case .place(let id, _) = mode { return model.config.position(id)?.name ?? id }
        return name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space3) {
            if !model.accessibility {
                Banner(status: .fail, text: "Perch needs permission to see and move windows.", button: "Allow") {
                    model.promptForAccessibility()
                    model.openAccessibilitySettings()
                }
            }
            steps
            Card {
                if let w = window, let screen = displayOf(w) {
                    HStack(spacing: DS.space2) {
                        if let icon = NSRunningApplication(processIdentifier: w.pid)?.icon {
                            Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(w.app).font(DS.headline)
                            Text(w.title.isEmpty ? "Untitled window" : w.title).font(DS.caption).foregroundStyle(DS.muted).lineLimit(1)
                        }
                    }
                    FrameMap(display: screen.frame, frames: [w.frame], width: 320)
                    let r = w.frame.relative(to: screen.frame)
                    Text("x \(fmtNumber(r.x)) · y \(fmtNumber(r.y)) · \(fmtNumber(r.w)) × \(fmtNumber(r.h)) on \(label(screen))")
                        .font(DS.coordinate).foregroundStyle(DS.muted)
                } else {
                    Text("Click any window to pick it.").font(DS.body).foregroundStyle(DS.muted)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            if mode == .new {
                TextField("Name, e.g. Browser left", text: $name).textFieldStyle(.roundedBorder)
                HStack {
                    Text("Shortcut").font(DS.body)
                    Spacer()
                    KeyRecorder(shortcut: shortcut, recording: $recording) { result in
                        switch result {
                        case .set(let s): shortcut = s
                        case .clear: shortcut = nil
                        case .invalid(let m): error = m
                        }
                    }
                }
            }
            if let error { Text(error).font(DS.callout).foregroundStyle(DS.fail).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button(mode == .new ? "Save Position" : "Save Place", action: save)
                    .buttonStyle(.perchPrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(window == nil || (mode == .new && name.trimmingCharacters(in: .whitespaces).isEmpty))
            }
        }
        .padding(DS.space4)
        .frame(width: 380)
        .background(DS.ground)
        .onAppear(perform: track)
        .onDisappear { timer?.invalidate() }
    }

    var steps: some View {
        VStack(alignment: .leading, spacing: DS.space1) {
            step(1, "Click the window you want, in any app.")
            step(2, "Move and size it to where it should go.")
            step(3, mode == .new ? "Name it, pick a shortcut, and save." : "Save. \(positionName) will put windows there on that display.")
        }
    }

    func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.space2) {
            Text("\(n)").font(DS.caption.weight(.bold)).foregroundStyle(DS.onAccent)
                .frame(width: 18, height: 18).background(Circle().fill(DS.accentFill))
            Text(text).font(DS.body).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Follows the focused window of whichever app is in front, live.
    func track() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            MainActor.assumeIsolated { refresh() }
        }
    }

    func refresh() {
        model.focusedWindow { w in if let w { window = w } }
    }

    func displayOf(_ w: WindowInfo) -> DisplayInfo? { displayFor(window: w.frame, in: model.screens) }

    func label(_ screen: DisplayInfo) -> String {
        model.displays.first { $0.displayID == screen.id }?.label ?? (screen.name.isEmpty ? "Display \(screen.id)" : screen.name)
    }

    func save() {
        guard let w = window else { return }
        var input: [String: JSONValue] = ["window": .number(Double(w.id))]
        let positionID: String
        switch mode {
        case .new:
            let text = name.trimmingCharacters(in: .whitespaces)
            positionID = Validation.slug(from: text)
            input["position"] = .string(positionID)
            input["name"] = .string(text)
            input["new"] = .bool(true)
        case .place(let id, let append):
            positionID = id
            input["position"] = .string(id)
            if append { input["append"] = .bool(true) }
        }
        model.run("positions.capture", input, showsErrors: false) { result in
            switch result {
            case .failure(let f):
                error = f.text
            case .success:
                if let shortcut {
                    model.run("positions.shortcut.set", ["position": .string(positionID), "shortcut": .string(shortcut)], showsErrors: false) { r in
                        if case .failure(let f) = r {
                            error = "Saved, but the shortcut wasn't: \(f.text)"
                        } else {
                            done()
                        }
                    }
                } else {
                    done()
                }
            }
        }
    }

    func done() {
        Overlays.showHUD(mode == .new ? "Saved \(name)." : "Saved a place for \(positionName).")
        model.page = .positions
        close()
    }
}
