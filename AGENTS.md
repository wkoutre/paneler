# AGENTS.md

For coding agents and reviewers working in this repository. [CONTRIBUTING.md](CONTRIBUTING.md) has the toolchain and the pull request rules; this file holds what an agent gets wrong without being told.

## Layout

- `Sources/PanelerCore`: Foundation only, builds and tests on Linux. Config (`paneler.json`), display matching, frame math, shortcuts, validation, and `Agent`, which implements every command the CLI and the GUI run. It reaches windows only through the `WindowSystem` protocol, so the tests drive it with a fake (`Tests/PanelerCoreTests/Fixtures.swift`).
- `Sources/PanelerSystem`: the macOS side of those protocols. Accessibility (`MacWindowSystem`), displays (CoreGraphics), Carbon hot keys (`HotKeys`).
- `Sources/Paneler`: the menu bar app. The socket server the CLI talks to, the config watcher, the Settings window, overlays, Sparkle.
- `cli/`: the `paneler` command (TypeScript, [incur](https://github.com/wevm/incur), compiled with Bun into `Contents/Helpers/paneler`). It only describes commands and passes inputs to the app; every check and write happens in `Agent`.
- `skills/paneler/SKILL.md`: the agent skill (see "The agent skill" below).
- `schema/paneler.schema.json`: the file's JSON Schema. `SchemaTests` fails when Paneler writes a key the schema lacks.

## Rules

- **One source of truth.** A command exists once, in `Agent.handle`. The Settings window and the menu call the same commands through the agent queue; the CLI sends them over the socket. Anything the GUI can do, the CLI can do, with the same name. A new GUI control needs its command in the same PR.
- **The app is the only writer of paneler.json.** The CLI never opens the file. Writes are atomic and `0600`.
- **Accessibility calls stay off the main thread**, on the agent's serial queue, with a short messaging timeout. The main thread never waits on that queue (a hung app would freeze the menu bar). The GUI calls the agent asynchronously.
- **No event taps, no Input Monitoring.** Shortcuts are Carbon `RegisterEventHotKey`. macOS refuses Option-only and Shift-only shortcuts; `Shortcut` refuses them first with a clear message. Drag to snap (`DragSnap`) watches the left mouse button and modifier keys with a listen-only `NSEvent` global monitor, which needs no Input Monitoring; it finds the moving window through `CGWindowList`, not Accessibility, and moves it with `zones.drop` on the agent queue.
- **Coordinates are points, top-left origin** (AX and `CGDisplayBounds`), everywhere in PanelerCore and paneler.json. Convert to Cocoa coordinates only at the AppKit edge (`Coordinates`).
- **Errors are `PanelerError` with a stable code and a hint** that names the command that fixes it. Agents read the code; don't rename codes.
- **Never touch real settings in tests.** Set `PANELER_HOME` to a temporary folder (`make test-live` does).
- **No network** beyond Sparkle's update check. No telemetry.

## Design

Read [DESIGN.md](DESIGN.md) before changing anything a person sees, and follow it: token names only, the shared controls, and its Do's and Don'ts. If you have the `design-loop` skill, run it for any new or restyled screen. The token block at the top of DESIGN.md is generated: change `Design/tokens.json`, then run `make tokens`. The rest is written by hand, so when a change makes a line there untrue, fix the line in the same pull request.

## Building

One Swift build at a time per Mac, always through make: `make test`, `make build`. The Makefile takes the same lock file as betterlink's, caps the compiler, and adds the Command Line Tools flags. Parallel builds ran a 24 GB Mac out of memory.

On Linux (cloud sessions, CI's `core` job) `swift test` and `make test-cli` run everything except the macOS targets. Their compile check is CI's `macos` job, and real window moves are `make test-live` on a test Mac.

## Testing

- PanelerCore: `make test`. A bug fix adds its failing case in the same commit.
- CLI: `make test-cli`, against a stand-in socket.
- Live: `make test-live` on a logged-in Mac whose build has Accessibility. It opens its own window (never a real app's), drives it only through `paneler`, and checks each move by reading the window back. Run it for any change to `PanelerSystem`, the app, or how a frame is computed.

## The agent skill

`skills/paneler/SKILL.md` is the skill people give their agents (`npx skills add wkoutre/paneler`, or Settings › Agents › Install Skill, the tour's `skill` step and `paneler agent-skill install`, which write the copy `make build` puts in `Contents/Resources/skills/paneler/`). It stays short on purpose: find or install the `paneler` command, learn it from `paneler --llms` and `--help`, what each command group changes, and what to leave to the person. Never copy command options or examples from `--help` into it; the command describes itself and can't go stale.

Its "What it can do" table is the one list of what the command can change. `make test` (`scripts/gen-skill.py --check`) fails when a command group is added, renamed or removed without the table following, or when the skill names a command or option that doesn't exist. It can't tell when a row's sentence no longer says what its group does, or when the install steps change (a new cask name, a new download link). Those are yours: read the skill against your change.

The install logic is `AgentSkill` in PanelerCore (agent folders from vercel-labs/skills' agent table). It never writes over a `paneler` skill folder that holds another skill, and each launch replaces an older Paneler skill with the app's. A test run never writes agents' real folders: with `PANELER_HOME` set the skill goes under `$PANELER_HOME/agent-home`, or `PANELER_SKILL_HOME`.

## The tour

Paneler has a tour: the first run and What's New, both drawn from the steps in `Tour/tour.json` ([docs/tour.md](docs/tour.md) says how it works and how to edit it). It is only useful while it is true, so every change is weighed against it.

`make test` fails when a new Settings page, setting control, command group or macOS permission has no step. It can't see a new command inside a group that already has a step, a new option, or a control that now does something else. Those, and everything below, take judgment, and it is yours to apply on every change:

**Add a step** when the change gives a person something new: something they can now do, a new page in Settings, a new built-in shortcut action, a new thing macOS will ask them to allow, or a new command group. A change that ships a feature without its step is not finished.

**Raise a step's `revision`**, and write its `changed` sentence, when what an existing step describes now behaves differently in a way someone who already saw the step would want to know: its default changed, it moved to another page, it needs a new permission, a shortcut changed, a limit went away. The sentence says what is different, not that something is.

**Change the words only** (no new revision) when the step was unclear or wrong and the feature is the same.

**Change nothing** for a bug fix that makes the app do what the step already says, a refactor, a performance change, tests, docs, CI. Say so on the PR's `Tour:` line with the reason. "Tour: none" alone fails the `tour` check.

**Remove a step** when its feature is gone, and add its id to `retired`.

When unsure whether a change is worth showing again, ask what a person who set Paneler up a month ago would be surprised by. If nothing, leave the revision alone.

Writing a step:

- Two or three plain sentences: what the thing is for, then what happens when the control is used. No feature lists, no exclamation marks, no dashes as punctuation, no "simply" or "just".
- Say what macOS will show before the button that makes it show.
- A step holds the real control, the one its page has, never a picture or a link to documentation.
- Every step with a control names the `paneler` command that does the same (`cli`). If the control has no command, add the command in the same PR. `cliWhy` is only for what macOS lets only a person do.
- Only what nobody can use Paneler without goes in tier `essential`, which is capped at six steps. Everything else is tier `more`.
- The tour never opens by itself except once, on the first run. Don't add anything that opens a window after an update, on a shortcut, or on a timer. The menu bar dot is the only cue, and it never stores anything.

Reviewing a pull request, check each of these and say which you checked:

1. Does the diff add or change something a person sees, can do, or is asked to allow? Then `Tour/tour.json` should have changed. A `Tour: none` line on such a PR is a finding.
2. Does a changed step still describe what its control does after this diff? Read the step's body against the code it drives.
3. If an existing feature behaves differently, was `revision` raised with a `changed` sentence that names the difference?
4. Does anything new in the GUI have its `paneler` command, and does the step show it?
5. Is the PR's `Tour:` line true?

## The changelog

The Changelog page in Settings, `paneler changelog list` and each GitHub Release's notes are one list, and nobody writes it: `scripts/gen-changelog.py` reads it from git history when the app is built. It reads the squash commits since the last `vX.Y.Z` tag, minus version bumps, Dependabot, and commits that only touch what release.yml's `paths-ignore` skips. So the PR title is the line. Write it for someone who uses Paneler. A `Changelog: <line>` in the squash message replaces it; `Changelog: none` leaves a change out. Never add a CHANGELOG file.

## Releasing

Every merge to main that changes the app releases it (RELEASING.md). Never bump the version by hand except on purpose for a minor or major (`scripts/set-version.sh minor` in the PR).
