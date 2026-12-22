import PanelerCore
import SwiftUI

/// Folder jumping: sending an Open or Save window to a folder. Every control
/// runs a `paneler folders` command.
struct FoldersPane: View {
    @ObservedObject var model: Model

    var settings: FolderSettings { model.config.folders }

    var body: some View {
        PageHeader(title: "Folders",
                   subtitle: "Send an Open or Save window straight to a folder you have open in Finder, a favorite or a recent one, instead of clicking your way there.")
        DSSection(nil) {
            FolderJumpToggle(model: model)
        } footer: {
            VStack(alignment: .leading, spacing: DS.Space.space2) {
                Text("Works in apps that use macOS's own Open and Save windows. A few apps, like GIMP and some Java apps, draw their own; Paneler leaves those alone.")
                if let e = model.lastError { Note(text: e, isError: true) }
                CommandHint(command: "paneler folders set --enabled \(settings.isEnabled ? "off" : "on")")
            }
        }
        if settings.isEnabled {
            DSSection("Ways to jump") {
                Toggle("Click a Finder window to jump to its folder", isOn: Binding(
                    get: { settings.jumpsOnFinderClick },
                    set: { model.run("folders.set", ["finderClick": .bool($0)]) }))
                ActionShortcutRow(model: model, action: .chooseFolder)
            } footer: {
                Text("The shortcut lists your folders over the Open or Save window. Pick one and the window goes there. It never presses Open, Save or Cancel.")
            }
            favorites
            recent
        }
        Color.clear.frame(height: 1).onAppear { model.refreshRecentFolders() }
    }

    @ViewBuilder var favorites: some View {
        DSSection("Favorites") {
            ForEach(settings.favorites ?? [], id: \.self) { path in
                FolderRow(path: path) {
                    DSIconButton(symbol: "minus", label: "Remove \(FolderPath.short(path)) from favorites", destructive: true) {
                        model.run("folders.remove", ["path": .string(path)])
                    }
                }
            }
            Button("Add Folder…") { model.addFavoriteFolder() }
        } footer: {
            CommandHint(command: "paneler folders add ~/Downloads")
        }
    }

    @ViewBuilder var recent: some View {
        if !model.recentFolders.isEmpty {
            DSSection("Recent") {
                ForEach(model.recentFolders, id: \.self) { path in FolderRow(path: path) { EmptyView() } }
                Button("Clear Recent Folders") { model.forgetRecentFolders() }
            } footer: {
                Text("Where Paneler sent a window lately. Kept on this Mac only.")
            }
        }
    }
}

/// The switch itself, on the Folders page and in the tour.
struct FolderJumpToggle: View {
    @ObservedObject var model: Model

    var body: some View {
        Toggle("Send Open and Save windows to your folders", isOn: Binding(
            get: { model.config.folders.isEnabled },
            set: { model.run("folders.set", ["enabled": .bool($0)]) }))
    }
}

private struct FolderRow<Trailing: View>: View {
    let path: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: DS.Space.space3) {
            Image(systemName: "folder").foregroundStyle(DS.Palette.textTertiary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Not asked of the disk: a drive that is away would hold up the page.
                Text((FolderPath.full(path) as NSString).lastPathComponent).font(DS.TextStyle.body).foregroundStyle(DS.Palette.text)
                Text(FolderPath.short(path)).font(DS.TextStyle.caption).foregroundStyle(DS.Palette.textTertiary)
            }
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: DS.Space.space2)
            trailing
        }
        .help(FolderPath.full(path))
    }
}
