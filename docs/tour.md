# The tour (design)

Status: built. `Tour/tour.json` is the list of steps. `scripts/gen-tour.py` turns it into `Sources/PanelerCore/TourRegistry.swift` and checks it against the app. `Sources/PanelerCore/Tour.swift` decides which steps to show, `Sources/PanelerCore/AgentTour.swift` is the `tour.*` commands, and `Sources/Paneler/Tour/` draws them. It follows betterlink's tour (same file shape, same rules), so a change to one is easy to carry to the other.

The tour is how Paneler introduces itself. It is one framework with three ways in:

1. **The first run.** Once, when Paneler starts on a Mac that has never finished or skipped the tour. A Mac that saw the welcome Paneler had before the tour (0.1.16 and older) counts as having seen the steps that welcome covered, so it gets What's New instead.
2. **What's New.** After an update, only the steps that were added or changed since this Mac last saw the tour.
3. **A replay.** The whole tour, or one topic, whenever someone asks: the menu's **Show the Tour…**, Settings › General › Tour, or `paneler tour show`.

All three show the same steps, drawn by the same views.

## What a person sees

A step fills the tour window: a tile, a title, two or three sentences saying what the thing is for, one control that does it (the same control its Settings page has, with its live status), and the `paneler` command that does the same.

The first run shows the essential steps one after another, at most six: what Paneler is, Accessibility, ready-made positions, your own position, opening at login, and setting Paneler up from an AI agent. Then it offers the other topics as cards (layouts, moving between displays, drop zones, updates, sync, Health, BTT import) to open or leave. **Skip Tour** is on every step, and closing the window does the same. After the first run, Settings opens on Positions.

What's New never opens by itself. When there is something new:

- Settings shows one line above its page ("New in Paneler: …" with **Show Me** and a dismiss button).
- The menu's first item reads **What's New in Paneler…** instead of **Show the Tour…**.
- A small dot sits on the menu bar icon until the menu is opened once. Paneler is used through shortcuts and its windows are rarely open, so without a mark on the icon What's New would never be found. The dot is not a window and asks for nothing; it is gone for that run once the menu has been seen, and nothing about it is stored.

Showing What's New, dismissing it, finishing the tour and skipping it all count as caught up.

A step that doesn't apply to this Mac is left out: the display moves step needs a second display. It stays unseen, so the day a second display is connected it is offered under What's New.

## The rules it follows

- **The first run opens once.** Skipped or closed, it doesn't come back by itself.
- **Not over an agent's work.** When the `paneler` command started Paneler (an agent setting it up), the first run waits for the person to open Settings or the menu's tour item instead of covering their screen.
- **An update never opens a window.** What's New is offered, not shown.
- **Ask where the reason is.** Accessibility has its own step that says what it is for before the button that asks. The tour asks macOS for nothing by itself.
- **Finish by doing.** A step holds the real control, not a picture of it. What is set in the tour is set.
- **Everything has a command.** Each step shows the `paneler` command that does the same, or says in one line why none can (a macOS permission only a person can grant).

## A step

```json
{
  "id": "open-at-login",
  "revision": 1,
  "title": "Open Paneler at login",
  "body": "…",
  "status": "openAtLogin",
  "control": "openAtLogin",
  "cli": "paneler login set on",
  "covers": { "commands": ["login"], "permissions": ["login-item"], "settings": ["SettingsView.model.openAtLogin"] }
}
```

| Field | Meaning |
|---|---|
| `id` | What Paneler remembers the person saw. Never changed and never reused. |
| `revision` | Starts at 1. Raising it shows the step again, under What's New, to people who saw the earlier one. |
| `changed` | One sentence on what is different, shown with a raised revision. Required from revision 2 on. |
| `title`, `body` | The words. Lengths and punctuation are checked. |
| `control`, `status`, `figure` | What the step holds, by name. A new name must be drawn in `Sources/Paneler/Tour/TourControls.swift`: the switches there have no default case, so the app doesn't build until it is. |
| `requires` | A condition this Mac must meet for the step to apply (`severalDisplays`). |
| `cli` / `cliWhy` | The command that does the same, or why there is none. One of the two is required when the step has a control. |
| `covers` | What the step accounts for: `pages`, `commands` (a command group), `permissions`, `settings`. The coverage check reads these. |

A topic groups steps: `id`, `title`, `summary` (its card), `symbol`, `tile` (a colour from `Design/tokens.json`), `tier` (`essential` is in the first run, `more` is offered after it) and `page` (where its settings live).

`seenBeforeTour` lists the steps the old welcome covered, at the revision it covered them. Leave it alone: it only describes Macs that updated from 0.1.16 or older.

## Adding or changing a step

When to do it is in [AGENTS.md](../AGENTS.md#the-tour). How:

1. Edit `Tour/tour.json`. A new feature gets a new step in the topic it belongs to, or a new topic with tier `more`.
2. If the step needs a control, status or figure that doesn't exist yet, name it in the JSON and draw it in `TourControls.swift`.
3. If the step's command is new, add it to `cli/src/bin.ts` (and `Agent`) first. A step can't name a command or option the CLI doesn't have.
4. Run `make tour`. It rewrites `TourRegistry.swift` and reports anything the tour doesn't cover.
5. `make test`.

To show an existing step again after its feature changed: raise `revision` by one and write `changed`. A wording fix needs neither. To remove a step: delete it and add its id to `retired`.

## What is checked for you

`make test` runs `scripts/gen-tour.py --check` before `swift test`. It reads the source as text, so it runs on Linux too.

| Check | Fails when |
|---|---|
| The registry is current | `TourRegistry.swift` doesn't match `Tour/tour.json` (run `make tour`). |
| Every page has a step | A case of `Page` (Settings' sidebar) is in no step's `covers.pages` and not under `exempt.pages`. |
| Every command group has a step | A group of agent commands (`positions`, `layouts`, `zones.edge`, …) is in no `covers.commands` and not exempt. |
| Every setting has a step | A `Toggle`, picker, `DSSelect`, slider, stepper, colour picker or `KeyRecorder` in Settings is bound to something no step covers. |
| Every permission has a step | The source asks macOS for something (Accessibility, a login item, a file or folder panel, Automation through `osascript`) that no step covers. An API for a prompt Paneler doesn't use today (camera, notifications, screen recording, input monitoring, …) fails too, until it has an entry and a step. |
| Nothing is stale | A step or an exemption names a page, command, setting or permission the app no longer has. |
| Commands are real | A step's `cli` names a command or option `cli/src/bin.ts` doesn't define. |
| The writing rules | A title over 48 characters, a body under 60 or over 330, a dash used as punctuation, an exclamation mark, a missing full stop, more than six essential steps. |
| Ids are never reused | A step uses an id listed under `retired`. |
| What the tour decides | `TourTests`: the first run, What's New, a replay, what counts as seen, the move from the old welcome, the `tour.*` commands. |

The `tour` check on every pull request (`.github/workflows/tour.yml`, `scripts/check-tour-pr.py`) adds what only a pull request shows:

- A PR that changes what ships (`Sources/`, `cli/src/`, `Info.plist`, the entitlements) changes `Tour/tour.json`, or its description says on a `Tour:` line why the tour stays as it is. "Tour: none" with no reason fails. The tour's own code doesn't count.
- A step's `revision` never goes down, and a raised one has a new `changed` sentence.
- A removed step's id is added to `retired`.

## Remembering what was seen

Per Mac, in `tour.json` in Paneler's local folder (`paneler config path` shows it; inside `PANELER_HOME` when that is set): `steps` maps a step's id to the revision that was shown, and `welcomed` says the first run was finished or skipped. Only the app writes it, on the agent queue, atomically and `0600`, through the same `tour.done` and `tour.reset` commands the CLI sends. It never syncs: the sync folder holds `paneler.json`, and what this Mac has seen is about this Mac.

## The command

```sh
paneler tour status                 # every topic and step, what was seen, what is new, each step's command
paneler tour show                   # open the tour window on the whole tour
paneler tour show --topic layouts   # or on one topic
paneler tour new                    # open it on What's New
paneler tour done                   # mark everything seen without showing it (or --topic, --step)
paneler tour reset                  # forget everything, so the first run comes back (or --topic, --step)
```

`tour status` is also the list an agent setting Paneler up can work through: each step carries the command that does what its control does. `tour show` and `tour new` need the app running; they open the window at once.

## For development

`PANELER_TOUR` changes what Paneler does at launch: `welcome` shows the first run, `new` shows What's New if anything is new, `off` shows neither (`scripts/e2e-live.py` uses it). The older `PANELER_NO_WELCOME=1` still means `off`. With `PANELER_HOME` set to a temporary folder the tour starts from nothing, as on a new Mac. `PANELER_SNAPSHOT_DIR` draws every tour step, in light and dark, with the Settings pages.
