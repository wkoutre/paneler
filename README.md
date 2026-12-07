# Perch

Perch puts windows exactly where you want them. You define **spots**: a named place for a window, with one exact frame per display (and, if you like, per resolution), and a keyboard shortcut. Press the shortcut and the focused window snaps into that spot on whichever display it is on. Press it again to cycle through more frames for the same spot.

Everything Perch does can be done from the `perch` command, so a coding agent can set up and use your spots as well as you can. Your spots live in one file, `perch.json`, which you can keep in iCloud Drive or Dropbox to share them between Macs.

Free and open source (MIT). No account, no telemetry; the only network request is the update check.

## What it does

- **Exact frames**: x, y, width and height in points, measured from a display's top-left corner (or its visible area below the menu bar, or any corner, or its center).
- **Per display, per resolution**: a spot can hold a frame for your studio display, another for your laptop, and another for the laptop when it runs at a different resolution. Displays are recognized by UUID, then vendor, model and serial, so they keep their names when you rearrange or reconnect them.
- **Your shortcuts**: any modifier combination with a letter, digit, arrow, F key or punctuation. Perch checks for clashes with macOS and other apps.
- **Save where it is now**: put a window where you want it, then **Save … Window as a Spot** in the menu bar (or `perch spots capture`).
- **Fallback**: on a display a spot has no frame for, Perch can scale a frame from another display, or tell you.
- **Doctor**: `perch doctor` checks everything that can stop a shortcut from working (permission, perch.json, shortcuts another app holds, displays and spots with no frame) and names the command that fixes each.
- **Sync**: point Perch at a folder your sync service keeps. Conflicting copies the service leaves behind are detected and shown.

## Install

Perch needs macOS 15 or later on Apple silicon.

```sh
brew install --cask wkoutre/tap/perch
```

Or download `Perch-macos.zip` from the [latest release](https://github.com/wkoutre/perch/releases/latest), unzip it, and move Perch.app to Applications. The first time you open it, macOS asks you to allow Perch in **System Settings › Privacy & Security › Accessibility**: that is the permission that lets one app move another app's windows. Perch asks for nothing else.

## The command

Perch.app includes the `perch` command. **Settings › General › Install the perch Command** (or `perch command install` from inside the app's bundle) links it into `~/.local/bin`. Homebrew links it for you.

```sh
perch status
perch doctor                      # what's wrong, and the command that fixes it
perch displays list
perch displays name 2 --as studio
perch spots add --name Code --shortcut ctrl+opt+cmd+1
perch spots frame set code --display studio --x 0 --y 0 --w 1720 --h 1440
perch spots frame set code --display laptop --x 0 --y 0 --w 1100 --h 900 --area visible
perch snap code --app Safari
perch move --x 100 --y 80 --w 1200 --h 800 --display studio
perch spots capture chat          # where the focused window is now
perch config check
perch sync folder "~/Library/Mobile Documents/com~apple~CloudDocs/Perch"
perch login set on                # open Perch at login
perch command install             # link perch into ~/.local/bin
```

Every command takes `--json`, and `perch --llms` prints the whole command reference for an agent. To give your agent the commands as tools:

```sh
perch skills add      # as an agent skill
perch mcp add         # as an MCP server for Claude Code, Cursor and others
```

Errors carry a stable code (`UNKNOWN_SPOT`, `NO_FRAME_FOR_DISPLAY`, `NO_ACCESSIBILITY`, ...) and a hint naming the command that fixes them.

## perch.json

Perch writes it; you can also edit it by hand, and Perch picks up the change at once. If an edit breaks it, Perch keeps using the last version that worked and shows the problem. `$schema` points at [schema/perch.schema.json](schema/perch.schema.json), so editors complete and check it.

```json
{
  "$schema": "https://raw.githubusercontent.com/wkoutre/perch/main/schema/perch.schema.json",
  "version": 1,
  "displays": {
    "studio": { "title": "Studio Display", "match": { "uuid": "…", "vendor": 1552, "model": 44568 }, "lastSize": "2560x1440" },
    "laptop": { "match": { "builtin": true }, "lastSize": "1512x982" }
  },
  "spots": [
    {
      "id": "code",
      "name": "Code",
      "shortcut": "ctrl+opt+cmd+1",
      "frames": [
        { "display": "studio", "x": 0, "y": 0, "w": 1720, "h": 1440 },
        { "display": "laptop", "x": 0, "y": 0, "w": 1100, "h": 900, "area": "visible" }
      ]
    }
  ]
}
```

## Security

Perch moves windows and nothing else. It is not sandboxed, because macOS doesn't allow Accessibility from the sandbox. The `perch` command reaches the app through a socket only your user can open, and the app checks the caller's user id. `perch.json` is written readable only by you, and Perch refuses one another user could change. See [SECURITY.md](SECURITY.md).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) has the toolchain and how to test without touching your real settings. [AGENTS.md](AGENTS.md) is for coding agents.

## License

MIT. See [LICENSE](LICENSE).
