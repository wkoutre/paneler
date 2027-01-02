import Foundation

public struct ValidationIssue: Codable, Equatable, Sendable, CustomStringConvertible {
    public enum Severity: String, Codable, Sendable { case error, warning }
    public var severity: Severity
    /// Where in paneler.json, e.g. "positions[code].frames[1].w".
    public var path: String
    public var message: String

    public init(_ severity: Severity, _ path: String, _ message: String) {
        self.severity = severity
        self.path = path
        self.message = message
    }

    public var description: String { "\(severity.rawValue): \(path): \(message)" }
}

/// The numbers of a frame, checked the same way in a command and in paneler.json.
enum FrameCheck {
    /// Far past any arrangement of displays, in points. Commands refuse more;
    /// a file that already has it keeps working, with a warning.
    static let limit = 100_000.0

    static func problems(x: Double, y: Double, w: Double, h: Double, unit: FrameUnit? = nil) -> [(field: String, message: String, severity: ValidationIssue.Severity)] {
        var out: [(field: String, message: String, severity: ValidationIssue.Severity)] = []
        for (name, v) in [("x", x), ("y", y), ("w", w), ("h", h)] {
            if !v.isFinite {
                out.append((name, "Must be a number.", .error))
            } else if unit == .percent, !((name == "x" || name == "y" ? -100 : 0)...100).contains(v) {
                // An offset can go left or up, from the middle with the center anchor.
                out.append((name, name == "x" || name == "y" ? "A percent here is from -100 to 100." : "A percent is from 0 to 100.", .error))
            } else if abs(v) > limit {
                out.append((name, "\(fmt(v)) is farther than any display reaches.", .warning))
            }
        }
        if !(w > 0) { out.append(("w", "Width must be more than 0.", .error)) }
        if !(h > 0) { out.append(("h", "Height must be more than 0.", .error)) }
        return out
    }
}

public enum Validation {
    /// Keys and ids: lowercase letters, digits and dashes, starting with a letter or digit.
    public static func isSlug(_ s: String) -> Bool {
        guard let first = s.unicodeScalars.first, s.count <= 64 else { return false }
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        return CharacterSet.alphanumerics.contains(first) && first != "-"
            && s.unicodeScalars.allSatisfy { ok.contains($0) }
    }

    /// A slug made from a name: "Code editor" → "code-editor".
    public static func slug(from name: String) -> String {
        let lowered = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        var out = ""
        var dash = false
        for ch in lowered.unicodeScalars {
            if CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789").contains(ch) {
                out.unicodeScalars.append(ch)
                dash = false
            } else if !out.isEmpty && !dash {
                out += "-"
                dash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "position" : String(out.prefix(64))
    }

    public static func check(_ config: PanelerConfig) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        func error(_ path: String, _ msg: String) { issues.append(.init(.error, path, msg)) }
        func warn(_ path: String, _ msg: String) { issues.append(.init(.warning, path, msg)) }

        if config.version > PanelerConfig.currentVersion {
            error("version", "This file was written by a newer Paneler (version \(config.version)). Update Paneler.")
        } else if config.version < 1 {
            error("version", "Version must be 1.")
        }

        for key in config.displays.keys.sorted() {
            let entry = config.displays[key]!
            if !isSlug(key) { error("displays.\(key)", "Display keys use lowercase letters, digits and dashes.") }
            if entry.match.isEmpty { error("displays.\(key).match", "Needs at least one of uuid, vendor and model, serial, or builtin.") }
            if (entry.match.vendor == nil) != (entry.match.model == nil) {
                error("displays.\(key).match", "vendor and model go together.")
            }
            if let s = entry.lastSize, DisplaySize(s) == nil {
                error("displays.\(key).lastSize", "\"\(s)\" isn't a size like 2560x1440.")
            }
        }

        var ids = Set<String>()
        var shortcuts: [Shortcut: String] = [:]
        for position in config.positions {
            let p = "positions[\(position.id)]"
            if !isSlug(position.id) { error("\(p).id", "Position ids use lowercase letters, digits and dashes.") }
            if !ids.insert(position.id).inserted { error("\(p).id", "Two positions have the id \"\(position.id)\".") }
            if position.name.trimmingCharacters(in: .whitespaces).isEmpty { error("\(p).name", "A position needs a name.") }
            if let other = Agent.position(called: position.name, in: config, except: position.id) {
                warn("\(p).name", "\"\(other.name)\" (\(other.id)) has the same name, so commands need their ids.")
            }
            if let text = position.shortcut {
                do {
                    let s = try Shortcut(text)
                    if let other = shortcuts[s] {
                        error("\(p).shortcut", "\(s) is already the shortcut for \(other).")
                    } else {
                        shortcuts[s] = position.id
                    }
                    if let taken = Shortcut.systemUse(s.description) {
                        warn("\(p).shortcut", taken)
                    }
                } catch let e as PanelerError {
                    error("\(p).shortcut", e.message)
                } catch {}
            }
            if let pin = position.display, config.displays[pin] == nil {
                error("\(p).display", "No display is named \"\(pin)\".")
            }
            if position.frames.isEmpty { warn("\(p).frames", "No frames yet, so the shortcut does nothing.") }
            for (i, f) in position.frames.enumerated() {
                let fp = "\(p).frames[\(i)]"
                if f.display != FrameSpec.anyDisplay, config.displays[f.display] == nil {
                    error("\(fp).display", "No display is named \"\(f.display)\".")
                }
                if let s = f.size, DisplaySize(s) == nil { error("\(fp).size", "\"\(s)\" isn't a size like 2560x1440.") }
                for bad in FrameCheck.problems(x: f.x, y: f.y, w: f.w, h: f.h, unit: f.unit) { issues.append(.init(bad.severity, "\(fp).\(bad.field)", bad.message)) }
            }
        }

        var layoutIDs = Set<String>()
        for layout in config.layouts {
            let p = "layouts[\(layout.id)]"
            if !isSlug(layout.id) { error("\(p).id", "Layout ids use lowercase letters, digits and dashes.") }
            if !layoutIDs.insert(layout.id).inserted { error("\(p).id", "Two layouts have the id \"\(layout.id)\".") }
            if layout.name.trimmingCharacters(in: .whitespaces).isEmpty { error("\(p).name", "A layout needs a name.") }
            if let other = Agent.layout(called: layout.name, in: config, except: layout.id) {
                warn("\(p).name", "\"\(other.name)\" (\(other.id)) has the same name, so commands need their ids.")
            }
            if let text = layout.shortcut {
                do {
                    let s = try Shortcut(text)
                    if let other = shortcuts[s] {
                        error("\(p).shortcut", "\(s) is already the shortcut for \(other).")
                    } else {
                        shortcuts[s] = layout.id
                    }
                    if let taken = Shortcut.systemUse(s.description) {
                        warn("\(p).shortcut", taken)
                    }
                } catch let e as PanelerError {
                    error("\(p).shortcut", e.message)
                } catch {}
            }
            for key in layout.screens where config.displays[key] == nil {
                error("\(p).screens", "No display is named \"\(key)\".")
            }
            if layout.windows.isEmpty { warn("\(p).windows", "No windows yet, so the layout does nothing.") }
            for (i, w) in layout.windows.enumerated() {
                let wp = "\(p).windows[\(i)]"
                if w.app.isEmpty { error("\(wp).app", "Needs the app's bundle id.") }
                if config.displays[w.display] == nil { error("\(wp).display", "No display is named \"\(w.display)\".") }
                if let s = w.size, DisplaySize(s) == nil { error("\(wp).size", "\"\(s)\" isn't a size like 2560x1440.") }
                for bad in FrameCheck.problems(x: w.x, y: w.y, w: w.w, h: w.h) { issues.append(.init(bad.severity, "\(wp).\(bad.field)", bad.message)) }
                if let d = w.desktop, d < 1 { error("\(wp).desktop", "Desktops count from 1.") }
            }
        }
        for key in config.shortcuts.keys.sorted() {
            let p = "shortcuts.\(key)"
            guard Action(rawValue: key) != nil else {
                error(p, "There's no action \"\(key)\". Actions: \(Action.allCases.map(\.rawValue).joined(separator: ", ")).")
                continue
            }
            do {
                let s = try Shortcut(config.shortcuts[key]!)
                if let other = shortcuts[s] {
                    error(p, "\(s) is already the shortcut for \(other).")
                } else {
                    shortcuts[s] = key
                }
                if let taken = Shortcut.systemUse(s.description) {
                    warn(p, taken)
                }
            } catch let e as PanelerError {
                error(p, e.message)
            } catch {}
        }
        for key in (config.zones.edges ?? [:]).keys.sorted() {
            let p = "zones.edges.\(key)"
            guard ScreenEdge(rawValue: key) != nil else {
                error(p, "There's no edge \"\(key)\". Edges: \(ScreenEdge.allCases.map(\.rawValue).joined(separator: ", ")).")
                continue
            }
            let id = config.zones.edges![key]!
            if id != ZoneSettings.off, DropZones.position(id, in: config) == nil {
                error(p, "There's no position \"\(id)\".")
            }
        }
        if let ms = config.animation.duration, !AnimationSettings.durations.contains(ms) {
            let r = AnimationSettings.durations
            warn("animation.duration", "\(ms) ms is outside \(r.lowerBound) to \(r.upperBound); Paneler uses \(config.animation.effectiveDuration) ms.")
        }
        return issues
    }

    /// Throws BAD_CONFIG listing every error, or returns the warnings.
    @discardableResult
    public static func require(_ config: PanelerConfig) throws -> [ValidationIssue] {
        let issues = check(config)
        let errors = issues.filter { $0.severity == .error }
        if !errors.isEmpty {
            throw PanelerError(.badConfig, errors.map(\.description).joined(separator: "\n"),
                             hint: "Fix paneler.json, or run `paneler config check` to see every problem.")
        }
        return issues
    }
}
