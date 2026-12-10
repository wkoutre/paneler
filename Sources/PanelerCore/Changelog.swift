import Foundation

/// What changed in each release, newest first: the Changelog page and
/// `paneler changelog list`.
///
/// Nobody writes it. scripts/gen-changelog.py reads it from git history when
/// the app is built (each release tag, and the pull request titles merged
/// since the one before) into Contents/Resources/changelog.json, and the
/// release workflow publishes the same entry as the GitHub Release's notes.
public struct Changelog: Codable, Equatable, Sendable {
    public struct Change: Codable, Equatable, Sendable, Hashable {
        public let text: String
        /// The pull request behind it, when the commit names one.
        public let pr: Int?

        public init(text: String, pr: Int? = nil) { self.text = text; self.pr = pr }
    }

    public struct Release: Codable, Equatable, Sendable, Identifiable {
        public let version: String
        /// The day it shipped, YYYY-MM-DD in UTC.
        public let date: String
        public let changes: [Change]
        public var id: String { version }

        public init(version: String, date: String, changes: [Change]) {
            self.version = version; self.date = date; self.changes = changes
        }

        /// The date as a Date, for formatting; nil if it isn't YYYY-MM-DD.
        public var day: Date? {
            let parts = date.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        }
    }

    /// owner/name on GitHub, for links to pull requests.
    public let repository: String?
    /// Newest first.
    public let releases: [Release]
    /// Changes merged after the newest release tag. Only a local build of an
    /// untagged commit has any; a release is always built from its tag.
    public let unreleased: [Change]?

    public init(repository: String?, releases: [Release], unreleased: [Change]? = nil) {
        self.repository = repository; self.releases = releases; self.unreleased = unreleased
    }

    public static let fileName = "changelog.json"

    public static func load(from url: URL) -> Changelog? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Changelog.self, from: data)
    }

    /// The changelog built into this copy of Paneler; nil when it was built
    /// without one (`swift run`, a source archive, or a clone with no history).
    public static func bundled(_ bundle: Bundle = .main) -> Changelog? {
        guard let url = bundle.url(forResource: "changelog", withExtension: "json") else { return nil }
        return load(from: url)
    }

    /// The pull request's page, when the change names one.
    public func link(for change: Change) -> URL? {
        guard let pr = change.pr, let repository, !repository.isEmpty else { return nil }
        return URL(string: "https://github.com/\(repository)/pull/\(pr)")
    }

    /// The releases newer than `since` (all when nil), newest first, at most `limit`.
    public func releases(since: String? = nil, limit: Int? = nil) -> [Release] {
        var out = releases
        if let since, let floor = Self.parts(since) {
            out = out.filter { Self.parts($0.version).map { floor.lexicographicallyPrecedes($0) } ?? false }
        }
        if let limit { out = Array(out.prefix(max(0, limit))) }
        return out
    }

    /// "0.1.22" as [0, 1, 22]; nil if it isn't three whole numbers.
    public static func parts(_ version: String) -> [Int]? {
        let p = version.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 3, p.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        return p.compactMap { $0 }
    }
}

// `paneler changelog list`: the same releases the Changelog page shows.
extension Agent {
    static let changelogCommands = ["changelog.list"]

    public struct ChangelogList: Encodable {
        public struct Change: Encodable {
            var text: String
            var pr: Int?
            var link: String?
        }
        public struct Release: Encodable {
            var version: String
            var date: String
            var changes: [Change]
        }
        var installed: String
        var releases: [Release]
        var note: String?
    }

    func changelogList(_ input: Input) throws -> ChangelogList {
        let since = try input.string("since")
        if let since, Changelog.parts(since) == nil {
            throw PanelerError(.badInput, "since must be a version such as 0.1.20.")
        }
        let limit = try input.int("limit")
        if let limit, limit < 1 { throw PanelerError(.badInput, "limit must be a whole number, 1 or more.") }
        guard let log = host.changelog else {
            return ChangelogList(installed: host.version, releases: [],
                                 note: "This copy of Paneler was built without its release history.")
        }
        let releases = log.releases(since: since, limit: limit).map { r in
            ChangelogList.Release(version: r.version, date: r.date, changes: r.changes.map {
                ChangelogList.Change(text: $0.text, pr: $0.pr, link: log.link(for: $0)?.absoluteString)
            })
        }
        return ChangelogList(installed: host.version, releases: releases)
    }
}
