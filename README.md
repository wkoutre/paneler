# Paneler

![Paneler in 20 seconds: a window gets its own exact spot on each display, one shortcut puts four scattered windows back, a window snaps left, right and full size, a letter on the keyboard presses a button, and three paneler commands run in a terminal](docs/media/paneler.gif)

The snapping glides here because the snap animation is on. It is off by default.

Paneler puts windows exactly where you want them. You define **positions**: a named place for a window, with one exact frame per display (and, if you like, per resolution), and a keyboard shortcut. Press the shortcut and the focused window snaps into that position on whichever display it is on. A position can hold more than one place on a display: press the shortcut again and the window moves to the next one.

Everything Paneler does can be done from the `paneler` command, so a coding agent can set up and use your positions as well as you can. Your positions live in one file, `paneler.json`, which you can keep in iCloud Drive or Dropbox to share them between Macs.

Free and open source (MIT). No account, no telemetry; the only network request is the update check.

Paneler was called Perch until December 2026. Updating from Perch keeps your positions, layouts, shortcuts and Accessibility permission; the app renames itself to Paneler.app and the command becomes `paneler`.

## What it does

- **Exact frames**: x, y, width and height in points, measured from a display's top-left corner (or its visible area below the menu bar, or any corner, or its center).
- **Per display, per resolution**: a position can hold a frame for your studio display, another for your laptop, and another for the laptop when it runs at a different resolution. Displays are recognized by UUID, then vendor, model and serial, so they keep their names when you rearrange or reconnect them.
- **Ready-made positions**: halves, thirds, quarters, maximize and center, for every display, in one click (or `paneler positions presets add halves`). Press left half again for two thirds, then one third.
- **Your shortcuts**: any modifier combination with a letter, digit, arrow, F key or punctuation. Paneler checks for clashes with macOS and other apps.
- **Save where it is now**: **New Position…** opens a small panel that shows, live, which window it will save and where that window is. Click a window, move it where you like, name it, pick a shortcut, save (or `paneler positions capture`).
- **Layouts**: put your windows where you like them (browser on the left of the big display, Messages on the right of the laptop) and save them as a layout in **Settings › Layouts**. One shortcut puts every window back, and with **Put back by itself** Paneler does it when you connect those displays again (or `paneler layouts save desk --shortcut ctrl+opt+cmd+l --auto`). Windows match by app, then title. Give **Save or Update a Layout** a shortcut too: press it wherever you are, pick a layout to update (Paneler shows what changes first) or save a new one (`paneler shortcuts set save-layout ctrl+opt+cmd+s`, or `paneler layouts save desk --update --dry-run`).
- **Desktops**: a layout remembers which Desktop each window was on. macOS lets an app move only the windows on the Desktop you're looking at, and refuses moves between Desktops (since macOS 15, without turning off System Integrity Protection), so press the layout's shortcut once on each Desktop.
- **Next and previous display**: one shortcut sends the window you're using to the next display, left to right, and another to the previous one. It keeps its place and its share of the screen, so a left half stays a left half. Set them in **Settings › Displays** (or `paneler shortcuts set next-display ctrl+opt+cmd+right`), or move once with `paneler move --display next`.
- **Drag to snap**: drag a window by its title bar and let go at a screen edge: left and right halves, maximize at the top, quarters in the corners (each edge can snap to any position, or nothing). Mark positions as **drop zones** and they show while you drag with Shift held; let go over one and the window fills it. Edges another display touches never snap, so moving between displays stays smooth. Set it up in **Settings › Drop Zones** (or `paneler zones`). If macOS's own tiling is on (System Settings › Desktop & Dock), Paneler leaves the edges it tiles to macOS; drop zones work either way.
- **Snap animation**: turn it on and a window you snap glides to its new place instead of jumping, at your display's refresh rate. Pick how long it takes (200 ms by default) and how it eases (ease out, ease in and out, snappy or linear) in **Settings › General** (or `paneler animation set --enabled on --duration 250 --easing snappy`). It's off by default. Moving a window to another display and putting a layout back stay instant, and so does everything while macOS's Reduce Motion is on.
- **Text size**: make everything Paneler shows larger or smaller, from 12 to 18 pt, in **Settings › General** (or `paneler text-size set --size large`). Buttons, rows and icons are drawn to match. It's kept on each Mac by itself.
- **Keyboard hints**: press a shortcut and every button, link, tab and field in the window you're using gets a short label of letters. Type a label, in lower or upper case, and Paneler clicks that control for you (the pointer goes back where it was). Set the shortcut in **Settings › Keyboard Hints** (or `paneler shortcuts set show-hints ctrl+opt+space`). Chrome, Brave, Arc, Dia, Edge and Electron apps show their pages to Accessibility only when asked, so Paneler asks while the hints show and turns it off again after.
- **Folder jumping**: while an app shows an Open or Save window, click a Finder window and the Open or Save window goes to that folder. Give **Choose a Folder** a shortcut and it lists the folders open in Finder, your favorites and recent ones over the window; pick one and it goes there. It works in apps that use macOS's own Open and Save windows; a few that draw their own, like GIMP and some Java apps, are left alone. Off by default: turn it on in **Settings › Folders** (or `paneler folders set --enabled on`), or jump once with `paneler folders jump ~/Downloads`. Paneler uses macOS's own Go to Folder, so the folders also show up in its list of recent places.
- **Other apps' controls, for agents**: `paneler ui list --app Mail` lists every control in a window as text (label, kind, value, frame), with no screenshot; `paneler ui press "Send" --app Mail` presses one by its label or id, and `paneler ui type "Hello" --into Subject --app Mail` types into a field. It uses the Accessibility permission Paneler already has.
- **Fallback**: on a display a position has no frame for, Paneler can scale a frame from another display, or tell you.
- **Doctor**: `paneler doctor` checks everything that can stop a shortcut from working (permission, paneler.json, shortcuts another app holds, displays and positions with no frame) and names the command that fixes each.
- **Coming from BetterTouchTool**: `paneler import btt` (or **Import from BetterTouchTool…** in Settings › Positions) turns your BetterTouchTool window actions into positions, keyboard shortcuts included. See [Moving from BetterTouchTool](#moving-from-bettertouchtool).
- **A tour**: the first time Paneler starts it walks through what it does, one step at a time, each with the real control and the `paneler` command that does the same. After an update, **What's New in Paneler…** in the menu (and a line at the top of Settings) shows only what changed. It never opens by itself after an update. `paneler tour status` lists every step for an agent setting Paneler up.
- **Sync**: point Paneler at a folder your sync service keeps. Conflicting copies the service leaves behind are detected and shown. If the folder isn't there (a drive that isn't connected), Paneler says so, changes nothing, and carries on when it's back. **This Mac Only** (`paneler sync reset`) keeps the settings you have now on this Mac.

## Install

Paneler needs macOS 15 or later on Apple silicon.

```sh
brew trust wkoutre/tap
brew install --cask wkoutre/tap/paneler
```

Or download `Paneler-macos.zip` from the [latest release](https://github.com/wkoutre/paneler/releases/latest), unzip it, and move Paneler.app to Applications. The first time you open it, macOS asks you to allow Paneler in **System Settings › Privacy & Security › Accessibility**: that is the permission that lets one app move another app's windows. Paneler asks for nothing else.

Paneler keeps itself up to date. It looks for a new version every hour, downloads it in the background, and restarts into it once nobody has used the Mac for two minutes (or when it quits). The menu shows **Restart to Update** while one waits. Turn either off under General, or with `paneler updates set`.

## The command

Paneler.app includes the `paneler` command. **Settings › Agents › Install Command** (or `paneler command install` from inside the app's bundle) links it into `~/.local/bin`. Homebrew links it for you.

```sh
paneler status
paneler doctor                      # what's wrong, and the command that fixes it
paneler positions presets add halves,thirds
paneler displays list
paneler displays name 2 --as studio
paneler positions add --name Code --shortcut ctrl+opt+cmd+1
paneler positions frame set code --display studio --x 0 --y 0 --w 1720 --h 1440
paneler positions frame set code --display laptop --x 0 --y 0 --w 1100 --h 900 --area visible
paneler snap code --app Safari
paneler move --x 100 --y 80 --w 1200 --h 800 --display studio
paneler move --display next             # the focused window, onto the next display
paneler shortcuts set next-display ctrl+opt+cmd+right
paneler shortcuts set previous-display ctrl+opt+cmd+left
paneler positions capture chat          # where the focused window is now
paneler ui list --app Mail --kind button    # every button in Mail's window, as text
paneler ui press "Send" --app Mail      # press one by its label (or its id)
paneler folders jump ~/Downloads        # send the Open or Save window showing now to a folder
paneler layouts save desk --auto        # remember where every window is
paneler layouts save desk --update --dry-run   # what saving again would change
paneler layouts apply desk              # and put them all back
paneler config check
paneler sync folder "~/Library/Mobile Documents/com~apple~CloudDocs/Paneler"
paneler login set on                # open Paneler at login
paneler updates status              # version, and any update waiting to install
paneler updates set --install off   # ask before installing updates
paneler command install             # link paneler into ~/.local/bin
paneler import btt --dry-run        # what would come over from BetterTouchTool
paneler tour status                 # every step of the tour, what's new, and each step's command
paneler changelog list --limit 3    # what changed in the last three releases
```

Every command takes `--json`, and `paneler --llms` prints the whole command reference for an agent.

## Agent skill

The Paneler skill ([skills/paneler/SKILL.md](skills/paneler/SKILL.md)) teaches a coding agent (Claude Code, Codex, Cursor and others) to find the `paneler` command, install Paneler first on a Mac that doesn't have it, and learn the commands from `paneler --llms`. Add it to your agents with:

```sh
npx skills add wkoutre/paneler
```

Or, on a Mac with Paneler, **Settings › Agents › Install Skill** adds it for every coding agent found there (or `paneler agent-skill install`). Paneler keeps an installed copy up to date with each update.

To give your agent the commands as tools instead:

```sh
paneler skills add      # one skill per command group
paneler mcp add         # as an MCP server for Claude Code, Cursor and others
```

Errors carry a stable code (`UNKNOWN_POSITION`, `NO_FRAME_FOR_DISPLAY`, `NO_ACCESSIBILITY`, ...) and a hint naming the command that fixes them.

## Moving from BetterTouchTool

```sh
paneler import btt --dry-run        # read BetterTouchTool directly and show what would change
paneler import btt                  # then do it
paneler import btt ~/Desktop/Mine.bttpreset   # or from a preset you exported (Presets › Export)
```

Without a file, the command asks BetterTouchTool for its triggers (`get_triggers`), so macOS asks once whether your terminal may control BetterTouchTool. It reads them and changes nothing in BetterTouchTool; turn those triggers off there yourself once Paneler has them.

What comes over, each as a position with the trigger's keyboard shortcut:

- **Move Window to Specific Size and Position**: the exact frame, on the display it sits on.
- **Halves, thirds, two thirds, quarters and maximize**: a frame for every connected display, in its visible area.
- **Move Window to Next Monitor**: becomes the shortcut for Paneler's Move to Next Display.
- **Move / Resize Window to Custom Position and Size**: anchors with point or percent offsets, fixed or percent sizes, fill to the edge, margins, size limits, grid cells and grid cycles (pressing again cycles, as in BetterTouchTool), and a pinned main, built-in or specific display.

What doesn't, listed with the reason: triggers that are off or only work in one app, actions that maximize or center on the next display or keep the window's current size or position, placements measured from another window, and fn shortcuts. Gestures and other non-keyboard triggers come over as positions without a shortcut. A position that already exists is left alone unless you pass `--replace`, and a shortcut another position uses isn't taken twice.

## paneler.json

Paneler writes it; you can also edit it by hand, and Paneler picks up the change at once. If an edit breaks it, Paneler keeps using the last version that worked and shows the problem. `$schema` points at [schema/paneler.schema.json](schema/paneler.schema.json), so editors complete and check it.

```json
{
  "$schema": "https://raw.githubusercontent.com/wkoutre/paneler/main/schema/paneler.schema.json",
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

Paneler moves windows, and presses or types in other apps only when you pick a hint, a `paneler ui` command asks, or folder jumping (off by default) or `paneler folders jump` sends an Open or Save window to a folder; it never does in System Settings or permission and password prompts. It is not sandboxed, because macOS doesn't allow Accessibility from the sandbox. The `paneler` command reaches the app through a socket only your user can open, and the app checks the caller's user id. `paneler.json` is written readable only by you, and Paneler refuses one another user could change. See [SECURITY.md](SECURITY.md).

## Support Paneler

Paneler is free and open source, and stays that way. If it saves you time, you can [pay what it's worth to you](https://buy.polar.sh/polar_cl_uvUZSxQ77PPlKCjcXWRMlHKhMqY6cZHYuLRTi3iSpJL) (from $1). It keeps the updates coming. The link is also in **Settings › General** and `paneler support`.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) has the toolchain and how to test without touching your real settings. [AGENTS.md](AGENTS.md) is for coding agents.

## License

MIT. See [LICENSE](LICENSE).
