import Foundation

/// Decides which connected display each named display in paneler.json is.
///
/// A fingerprint is matched by, strongest first: the display UUID (same monitor
/// on this Mac), the serial number (same monitor on any Mac), vendor and model
/// (same kind of monitor), built-in (any MacBook screen), and for identical
/// monitors without serials their left-to-right order. Each named display gets
/// at most one connected display and the other way round.
public enum DisplayMatcher {
    /// Display id → key in `entries`, for every connected display that matches one.
    public static func assign(_ entries: [String: DisplayEntry], to displays: [DisplayInfo]) -> [UInt32: String] {
        var pairs: [(key: String, id: UInt32, score: Int)] = []
        for (key, entry) in entries {
            for d in displays {
                if let s = score(entry.match, d, among: displays) { pairs.append((key, d.id, s)) }
            }
        }
        pairs.sort { $0.score != $1.score ? $0.score > $1.score : ($0.key != $1.key ? $0.key < $1.key : $0.id < $1.id) }
        var result: [UInt32: String] = [:]
        var usedKeys = Set<String>()
        for p in pairs where result[p.id] == nil && !usedKeys.contains(p.key) {
            result[p.id] = p.key
            usedKeys.insert(p.key)
        }
        return result
    }

    /// The connected display for `key`, if it's connected.
    public static func display(for key: String, entries: [String: DisplayEntry], displays: [DisplayInfo]) -> DisplayInfo? {
        let map = assign(entries, to: displays)
        return displays.first { map[$0.id] == key }
    }

    /// How well `match` fits `d`; nil when it can't be this display.
    static func score(_ match: DisplayMatch, _ d: DisplayInfo, among displays: [DisplayInfo]) -> Int? {
        if match.isEmpty { return nil }
        if let u = match.uuid, let du = d.uuid, u.caseInsensitiveCompare(du) == .orderedSame { return 10_000 }

        var s = 0
        if let b = match.builtin {
            guard b == d.builtin else { return nil }
            if b { s += 40 }
        }
        if let v = match.vendor, let m = match.model {
            guard v == d.vendor, m == d.model else { return nil }
            s += 100
        }
        if let serial = match.serial, serial != 0, d.serial != 0 {
            guard serial == d.serial else { return nil }
            s += 200
        }
        if let order = match.order, order == rank(of: d, among: displays) { s += 10 }
        return s > 0 ? s : nil
    }

    /// `d`'s place, left to right, among connected displays of its vendor and model.
    public static func rank(of d: DisplayInfo, among displays: [DisplayInfo]) -> Int {
        let same = arrangementOrder(displays.filter { $0.vendor == d.vendor && $0.model == d.model })
        return same.firstIndex { $0.id == d.id } ?? 0
    }

    /// The fingerprint to store when you name `d`.
    public static func fingerprint(of d: DisplayInfo, among displays: [DisplayInfo]) -> DisplayMatch {
        if d.builtin { return DisplayMatch(uuid: d.uuid, builtin: true) }
        let twins = displays.filter { $0.vendor == d.vendor && $0.model == d.model }.count > 1
        return DisplayMatch(
            uuid: d.uuid,
            vendor: d.vendor,
            model: d.model,
            serial: d.serial == 0 ? nil : d.serial,
            builtin: false,
            order: twins ? rank(of: d, among: displays) : nil
        )
    }
}
