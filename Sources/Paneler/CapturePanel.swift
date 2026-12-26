import AppKit
import PanelerCore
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
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: CaptureView.width, height: DS.scaled(420)),
                            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.title = mode == .new ? "New Position" : "Set a Place"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = NSColor(DS.Palette.canvas)
        // The panel follows its content, which grows with an error or a larger
        // text size, keeping its top left corner.
        let host = NSHostingView(rootView: CaptureView(model: model, mode: mode, close: { [weak self] in self?.close() },
                                                       onSize: { [weak panel] size in
            guard let panel, size.width > 0, size.height > 0 else { return }
            WindowSize.resize(panel, to: panel.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size)
        }))
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        if let screen = NSScreen.main {
            let v = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: v.maxX - CaptureView.width - 20, y: v.maxY - 20))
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
    /// Told the size its content needs, whenever that changes.
    var onSize: ((CGSize) -> Void)? = nil

    static var width: CGFloat { DS.scaled(380) }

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
        VStack(alignment: .leading, spacing: DS.Space.space3) {
            if !model.accessibility {
                Banner(status: .fail, text: "Paneler needs permission to see and move windows.", button: "Allow") {
                    model.promptForAccessibility()
                    model.openAccessibilitySettings()
                }
            }
            steps
            Card(padding: DS.Space.space3) {
                if let w = window, let screen = displayOf(w) {
                    HStack(spacing: DS.Space.space2) {
                        if let icon = NSRunningApplication(processIdentifier: w.pid)?.icon {
                            Image(nsImage: icon).resizable().frame(width: DS.scaled(24), height: DS.scaled(24)).accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(w.app).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                            Text(w.title.isEmpty ? "Untitled window" : w.title).font(DS.TextStyle.caption)
                                .foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        StatusBadge(.ok, "Following")
                    }
                    FrameMap(display: screen.frame, frames: [w.frame], width: CaptureView.width - 2 * DS.Space.space4 - 2 * DS.Space.space3)
                    let r = w.frame.relative(to: screen.frame)
                    // The numbers never truncate; a long display name gives way.
                    HStack(spacing: DS.Space.space2) {
                        Text("x \(fmtNumber(r.x))  y \(fmtNumber(r.y))  \(fmtNumber(r.w)) × \(fmtNumber(r.h))")
                            .font(DS.TextStyle.code).foregroundStyle(DS.Palette.textSecondary)
                            .lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                        Text(label(screen))
                            .font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                            .lineLimit(1).truncationMode(.tail)
                    }
                } else {
                    VStack(spacing: DS.Space.space2) {
                        Image(systemName: "cursorarrow.click.2").font(.system(size: DS.text(22))).foregroundStyle(DS.Palette.textTertiary)
                        Text("Click any window to pick it.").foregroundStyle(DS.Palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: DS.scaled(140))
                }
            }
            if mode == .new {
                DSSection {
                    HStack(spacing: DS.Space.space3) {
                        Text("Name").foregroundStyle(DS.Palette.text)
                        DSTextField(label: "Name", text: $name, prompt: "e.g. Browser left")
                    }
                    HStack {
                        Text("Shortcut").foregroundStyle(DS.Palette.text)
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
            }
            if let error { Note(text: error, isError: true) }
            HStack {
                Button("Cancel", action: close).buttonStyle(.dsSecondaryLarge).keyboardShortcut(.cancelAction)
                Spacer()
                Button(mode == .new ? "Save Position" : "Save Place", action: save)
                    .buttonStyle(.dsPrimaryLarge)
                    .keyboardShortcut(.defaultAction)
                    .disabled(window == nil || (mode == .new && name.trimmingCharacters(in: .whitespaces).isEmpty))
            }
        }
        .padding(DS.Space.space4)
        .frame(width: CaptureView.width)
        .background(DS.Palette.canvas)
        .dsDefaults()
        // Its own height, whatever size the panel is at the moment.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSize?($0) }
        .onAppear(perform: track)
        .onDisappear { timer?.invalidate() }
    }

    var steps: some View {
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            step(1, "Click the window you want, in any app.")
            step(2, "Move and size it to where it should go.")
            step(3, mode == .new ? "Name it, pick a shortcut, and save." : "Save. \(positionName) will put windows there on that display.")
        }
    }

    func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
            Text("\(n)").font(DS.TextStyle.caption.weight(.bold)).foregroundStyle(DS.Palette.accentText)
                .frame(width: DS.scaled(18), height: DS.scaled(18)).background(Circle().fill(DS.Palette.accentTint))
            Text(text).font(DS.TextStyle.body).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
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
                error = f.guiText
            case .success:
                if let shortcut {
                    model.run("positions.shortcut.set", ["position": .string(positionID), "shortcut": .string(shortcut)], showsErrors: false) { r in
                        if case .failure(let f) = r {
                            error = "Saved, but the shortcut wasn't: \(f.guiText)"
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
