import Foundation

/// Keyboard hints: every control in the window you're using gets a short
/// label of letters; typing a label presses its control. The labels and the
/// typing live here so they are tested without a screen; the app draws them.
public enum HintLabels {
    /// Home row first, then the rows above and below, so the first controls in
    /// reading order get the easiest keys.
    public static let alphabet = Array("ASDFJKLGHEWRUIOQTYPCMVNXBZ")

    /// `count` labels, none the start of another, so a label is picked the
    /// moment it's typed in full. As short as they can be: up to 26 controls
    /// get one letter each; past that, the last letters become two-letter
    /// prefixes, starting from the least easy key.
    public static func make(_ count: Int, alphabet: [Character] = alphabet) -> [String] {
        guard count > 0, alphabet.count > 1 else { return [] }
        // Breadth first: replace a label with itself plus each letter until
        // there are enough. The expanded ones come from the end of the
        // alphabet so the home row stays single letters as long as possible.
        var labels = alphabet.map(String.init)
        while labels.count < count {
            let shortest = labels.map(\.count).min()!
            guard let i = labels.lastIndex(where: { $0.count == shortest }) else { break }
            let prefix = labels.remove(at: i)
            labels.append(contentsOf: alphabet.map { prefix + String($0) })
        }
        // Shortest first, so the first controls in reading order get the single letters.
        let ordered = labels.enumerated().sorted { a, b in
            a.element.count != b.element.count ? a.element.count < b.element.count : a.offset < b.offset
        }.map(\.element)
        return Array(ordered.prefix(count))
    }
}

/// What typing does while hints show.
public struct HintSession: Sendable {
    public let labels: [String: UIControl]
    /// The letters typed so far.
    public private(set) var typed = ""

    public enum Outcome: Equatable, Sendable {
        /// Still a prefix of some labels: show only those.
        case narrowed(String)
        /// A whole label: press this control.
        case picked(UIControl)
        /// No label starts with that; the key is ignored.
        case noMatch
        /// Backspace with nothing typed, or Escape: close the hints.
        case cancel
    }

    /// Labels the controls in reading order.
    public init(_ controls: [UIControl]) {
        let ordered = UIQuery.readingOrder(controls)
        labels = Dictionary(uniqueKeysWithValues: zip(HintLabels.make(ordered.count), ordered))
    }

    /// The labels still matching what was typed.
    public var showing: [String] { labels.keys.filter { $0.hasPrefix(typed) }.sorted() }

    public mutating func type(_ key: Character) -> Outcome {
        let next = typed + String(key).uppercased()
        if let control = labels[next] { typed = next; return .picked(control) }
        guard labels.keys.contains(where: { $0.hasPrefix(next) }) else { return .noMatch }
        typed = next
        return .narrowed(typed)
    }

    public mutating func backspace() -> Outcome {
        guard !typed.isEmpty else { return .cancel }
        typed.removeLast()
        return .narrowed(typed)
    }
}
