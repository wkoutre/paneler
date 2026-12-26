---
name: paneler
description: Use the Paneler Mac app through its paneler command, installing it first if it is missing. Use when someone wants windows snapped to exact places with their own keyboard shortcuts, per display, saved window layouts, drag to snap, moving windows between displays, pressing buttons in other Mac apps by label, or mentions Paneler.
---

# Paneler

Paneler is a free, open-source Mac app (macOS 15 or later, Apple silicon) that snaps windows to places the person defines, with one exact frame per display and their own keyboard shortcuts. Its `paneler` command can change everything the app's window can, and every setting lives in one file, paneler.json, which only the app writes.

## 1. Find the command

```sh
command -v paneler || ls /Applications/Paneler.app/Contents/Helpers/paneler
```

- A path from `command -v`: run `paneler`.
- Only the second path: the app is installed but the command isn't on the PATH. Run it by that full path, or link it with `paneler command install` run by that path (as the app's **Settings › Agents › Install Command** does; it never replaces another program called paneler).
- Neither: Paneler isn't installed. Install it as below.

## 2. Install it if it is missing

Ask the person first: this installs an app on their Mac. With Homebrew, which also puts `paneler` on the PATH:

```sh
brew trust wkoutre/tap
brew install --cask wkoutre/tap/paneler
```

If `brew install` says Paneler is already installed while step 1 found nothing, the app was deleted without Homebrew: use `brew reinstall --cask wkoutre/tap/paneler`.

Without Homebrew, download `Paneler-macos.zip` from https://github.com/wkoutre/paneler/releases/latest, move Paneler.app to /Applications, open it, and link the command as in step 1. Paneler needs the Accessibility permission to move other apps' windows: macOS asks when Paneler first opens, and only the person can allow it. Then `paneler doctor` should report each check as ok.

## 3. Learn the commands from the command

Don't guess commands or options. The command describes itself, and is always current:

- `paneler --llms`: every command, one line each.
- `paneler <group> --help`, or `paneler <group> <command> --schema`, for one command's options.
- `paneler skills add` installs one skill per command group, if you want the full reference loaded as skills.
- Output is TOON, which is compact. Add `--json` when you parse it. Every error has a stable code and a hint naming the command that fixes it.

## 4. What it can do

| Commands | What they change |
| --- | --- |
| `status` · `doctor` | See the setup at a glance; check everything that can stop a shortcut from working, each with the command that fixes it. |
| `positions` | Positions: a named place for a window with a shortcut and one frame per display (or several, stepped through by pressing again), ready-made halves and thirds, and capturing where a window is now. |
| `snap` · `move` · `preview` | Snap a window into a position, move it once to an exact frame or the next display, or outline where it would go. |
| `layouts` | Where every app's windows go for a set of displays, put back by one shortcut or by itself when those displays connect. |
| `displays` · `windows` | The displays Paneler knows and their names; the windows it can move, and putting a snapped window back as it was. |
| `shortcuts` | Clashes with other apps, and Paneler's own actions: next and previous display, Save Layout, keyboard hints, choosing a folder. |
| `zones` · `animation` | Drag to snap at screen edges and drop zones, and a snapped window getting its old size back when dragged away; windows gliding into place. |
| `folders` | Folder jumping: sending the Open or Save window an app shows to a folder open in Finder, a favorite or a recent one. Off until turned on. |
| `ui` | Other apps' controls read as text, pressed by label, typed into; keyboard hints on screen. |
| `text-size` | How large Paneler's own words are, on this Mac, with buttons, rows and icons to match. |
| `config` · `sync` | paneler.json: where it is, checking it, and keeping it in a folder a sync service shares between Macs. |
| `login` · `updates` · `command` | Open at login (which also reopens Paneler if it crashes), automatic updates, and linking the paneler command into ~/.local/bin. |
| `import` | Window positions brought over from BetterTouchTool. |
| `tour` · `changelog` · `support` | The tour (every feature with its command), what changed in each release, and where to support Paneler. |
| `agent-skill` | This skill, installed for the coding agents on the Mac (Claude Code, Codex, Cursor and others). |

## Working with the person

- Look before changing: `paneler status`, `paneler displays list` and `paneler positions list` show what is set up.
- Ask how they like their windows on each display before adding positions. Check each with `paneler snap <position> --dry-run`, which says where a window would go without moving it.
- Change paneler.json only through the paneler command, never by editing the file. Changes show in the app at once.
- A shortcut needs Control or Command (macOS refuses ones made of only Option and Shift, except on F keys). `paneler shortcuts check` finds clashes with macOS and other apps.
- Don't turn on Open at login, change updates or point Sync at a folder unless the person asks.
- Some steps only the person can take: allowing Accessibility in System Settings, and the first press of a shortcut. Say what they will see, then wait for them.
