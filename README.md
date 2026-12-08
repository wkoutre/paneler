# Perch

Perch puts windows exactly where you want them. You define **positions**: a named place for a window, with one exact frame per display (and, if you like, per resolution), and a keyboard shortcut. Press the shortcut and the focused window snaps into that position on whichever display it is on. A position can hold more than one place on a display: press the shortcut again and the window moves to the next one.

Everything Perch does can be done from the `perch` command, so a coding agent can set up and use your positions as well as you can. Your positions live in one file, `perch.json`, which you can keep in iCloud Drive or Dropbox to share them between Macs.

Free and open source (MIT). No account, no telemetry; the only network request is the update check.

## What it does

- **Exact frames**: x, y, width and height in points, measured from a display's top-left corner (or its visible area below the menu bar, or any corner, or its center).
- **Per display, per resolution**: a position can hold a frame for your studio display, another for your laptop, and another for the laptop when it runs at a different resolution. Displays are recognized by UUID, then vendor, model and serial, so they keep their names when you rearrange or reconnect them.
- **Ready-made positions**: halves, thirds, quarters, maximize and center, for every display, in one click (or `perch positions presets add halves`). Press left half again for two thirds, then one third.
- **Your shortcuts**: any modifier combination with a letter, digit, arrow, F key or punctuation. Perch checks for clashes with macOS and other apps.
- **Save where it is now**: **New Position…** opens a small panel that shows, live, which window it will save and where that window is. Click a window, move it where you like, name it, pick a shortcut, save (or `perch positions capture`).
- **Layouts**: put your windows where you like them (browser on the left of the big display, Messages on the right of the laptop) and save them as a layout in **Settings › Layouts**. One shortcut puts every window back, and with **Put back by itself** Perch does it when you connect those displays again (or `perch layouts save desk --shortcut ctrl+opt+cmd+l --auto`). Windows match by app, then title. Give **Save or Update a Layout** a shortcut too: press it wherever you are, pick a layout to update (Perch shows what changes first) or save a new one (`perch shortcuts set save-layout ctrl+opt+cmd+s`, or `perch layouts save desk --update --dry-run`).
- **Desktops**: a layout remembers which Desktop each window was on. macOS lets an app move only the windows on the Desktop you're looking at, and refuses moves between Desktops (since macOS 15, without turning off System Integrity Protection), so press the layout's shortcut once on each Desktop.
- **Next and previous display**: one shortcut sends the window you're using to the next display, left to right, and another to the previous one. It keeps its place and its share of the screen, so a left half stays a left half. Set them in **Settings › Displays** (or `perch shortcuts set next-display ctrl+opt+cmd+right`), or move once with `perch move --display next`.
- **Drag to snap**: drag a window by its title bar and let go at a screen edge: left and right halves, maximize at the top, quarters in the corners (each edge can snap to any position, or nothing). Mark positions as **drop zones** and they show while you drag with Shift held; let go over one and the window fills it. Edges another display touches never snap, so moving between displays stays smooth. Set it up in **Settings › Drop Zones** (or `perch zones`). If macOS's own tiling is on (System Settings › Desktop & Dock), Perch leaves the edges it tiles to macOS; drop zones work either way.
- **Fallback**: on a display a position has no frame for, Perch can scale a frame from another display, or tell you.
- **Doctor**: `perch doctor` checks everything that can stop a shortcut from working (permission, perch.json, shortcuts another app holds, displays and positions with no frame) and names the command that fixes each.
- **Coming from BetterTouchTool**: `perch import btt` (or **Import from BetterTouchTool…** in Settings › Positions) turns your BetterTouchTool window actions into positions, keyboard shortcuts included. See [Moving from BetterTouchTool](#moving-from-bettertouchtool).
- **A tour**: the first time Perch starts it walks through what it does, one step at a time, each with the real control and the `perch` command that does the same. After an update, **What's New in Perch…** in the menu (and a line at the top of Settings) shows only what changed. It never opens by itself after an update. `perch tour status` lists every step for an agent setting Perch up.
- **Sync**: point Perch at a folder your sync service keeps. Conflicting copies the service leaves behind are detected and shown.

## Install

Perch needs macOS 15 or later on Apple silicon.

```sh
brew install --cask wkoutre/tap/perch
```

Or download `Perch-macos.zip` from the [latest release](https://github.com/wkoutre/perch/releases/latest), unzip it, and move Perch.app to Applications. The first time you open it, macOS asks you to allow Perch in **System Settings › Privacy & Security › Accessibility**: that is the permission that lets one app move another app's windows. Perch asks for nothing else.

Perch keeps itself up to date. It looks for a new version every hour, downloads it in the background, and restarts into it once nobody has used the Mac for two minutes (or when it quits). The menu shows **Restart to Update** while one waits. Turn either off under General, or with `perch updates set`.

## The command

Perch.app includes the `perch` command. **Settings › General › Install the perch Command** (or `perch command install` from inside the app's bundle) links it into `~/.local/bin`. Homebrew links it for you.

```sh
perch status
perch doctor                      # what's wrong, and the command that fixes it
perch positions presets add halves,thirds
perch displays list
perch displays name 2 --as studio
perch positions add --name Code --shortcut ctrl+opt+cmd+1
perch positions frame set code --display studio --x 0 --y 0 --w 1720 --h 1440
perch positions frame set code --display laptop --x 0 --y 0 --w 1100 --h 900 --area visible
perch snap code --app Safari
perch move --x 100 --y 80 --w 1200 --h 800 --display studio
perch move --display next             # the focused window, onto the next display
perch shortcuts set next-display ctrl+opt+cmd+right
perch shortcuts set previous-display ctrl+opt+cmd+left
perch positions capture chat          # where the focused window is now
perch layouts save desk --auto        # remember where every window is
perch layouts save desk --update --dry-run   # what saving again would change
perch layouts apply desk              # and put them all back
perch config check
perch sync folder "~/Library/Mobile Documents/com~apple~CloudDocs/Perch"
perch login set on                # open Perch at login
perch updates status              # version, and any update waiting to install
perch updates set --install off   # ask before installing updates
perch command install             # link perch into ~/.local/bin
perch import btt --dry-run        # what would come over from BetterTouchTool
perch tour status                 # every step of the tour, what's new, and each step's command
```

Every command takes `--json`, and `perch --llms` prints the whole command reference for an agent. To give your agent the commands as tools:

```sh
perch skills add      # as an agent skill
perch mcp add         # as an MCP server for Claude Code, Cursor and others
```

Errors carry a stable code (`UNKNOWN_POSITION`, `NO_FRAME_FOR_DISPLAY`, `NO_ACCESSIBILITY`, ...) and a hint naming the command that fixes them.

## Moving from BetterTouchTool

```sh
perch import btt --dry-run        # read BetterTouchTool directly and show what would change
perch import btt                  # then do it
perch import btt ~/Desktop/Mine.bttpreset   # or from a preset you exported (Presets › Export)
```

Without a file, the command asks BetterTouchTool for its triggers (`get_triggers`), so macOS asks once whether your terminal may control BetterTouchTool. It reads them and changes nothing in BetterTouchTool; turn those triggers off there yourself once Perch has them.

What comes over, each as a position with the trigger's keyboard shortcut:

- **Move Window to Specific Size and Position**: the exact frame, on the display it sits on.
- **Halves, thirds, two thirds, quarters and maximize**: a frame for every connected display, in its visible area.
- **Move Window to Next Monitor**: becomes the shortcut for Perch's Move to Next Display.
- **Move / Resize Window to Custom Position and Size**: anchors with point or percent offsets, fixed or percent sizes, fill to the edge, margins, size limits, grid cells and grid cycles (pressing again cycles, as in BetterTouchTool), and a pinned main, built-in or specific display.

What doesn't, listed with the reason: triggers that are off or only work in one app, actions that maximize or center on the next display or keep the window's current size or position, placements measured from another window, and fn shortcuts. Gestures and other non-keyboard triggers come over as positions without a shortcut. A position that already exists is left alone unless you pass `--replace`, and a shortcut another position uses isn't taken twice.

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
  "positions": [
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
