import PanelerCore
import SwiftUI

/// Every release of Paneler, newest first, with what it changed. Read from the
/// changelog built into the app (scripts/gen-changelog.py writes it from git
/// history at build time), so it is never out of step with the releases, and
/// it is the same list `paneler changelog list` gives.
struct ChangelogPane: View {
    private var log: Changelog? { AppHost.changelog }
    private var installed: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        PageHeader(title: "Changelog",
                   subtitle: "What changed in each release of Paneler, newest first. Paneler updates itself, so this is also what reached your Mac.")
        if let log, !(log.releases.isEmpty && (log.unreleased ?? []).isEmpty) {
            if let unreleased = log.unreleased, !unreleased.isEmpty {
                ChangelogSection(title: "Not released yet", detail: "In this build only", current: false,
                                 changes: unreleased, log: log)
            }
            ForEach(log.releases) { release in
                ChangelogSection(title: "Paneler \(release.version)",
                                 detail: release.day?.formatted(date: .long, time: .omitted) ?? release.date,
                                 current: release.version == installed,
                                 changes: release.changes, log: log)
            }
            CommandHint(command: "paneler changelog list --limit 3")
        } else {
            DSSection {
                Text("This copy of Paneler was built without its release history, so it has no changelog. Every release lists its changes on GitHub.")
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One release: its version, date and whether it is the one running, then a
/// row per change, each linked to its pull request.
private struct ChangelogSection: View {
    let title: String
    let detail: String
    let current: Bool
    let changes: [Changelog.Change]
    let log: Changelog

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.space2) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.space2) {
                Text(title).font(DS.TextStyle.headline).foregroundStyle(DS.Palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
                if current { StatusBadge(.ok, "This Version") }
            }
            DSSection {
                if changes.isEmpty {
                    Text("Maintenance: nothing you would notice changed.")
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.space3) {
                        Text(change.text)
                            .foregroundStyle(DS.Palette.text)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DS.Space.space2)
                        if let pr = change.pr, let url = log.link(for: change) {
                            Link("#\(pr)", destination: url)
                                .font(DS.TextStyle.caption)
                                .foregroundStyle(DS.Palette.accentText)
                                .help("Open pull request #\(pr) on GitHub")
                        }
                    }
                }
            }
        }
    }
}
