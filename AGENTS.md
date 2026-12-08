# AGENTS.md

For coding agents and reviewers working in this repository. [CONTRIBUTING.md](CONTRIBUTING.md) has the toolchain and the pull request rules; this file holds what an agent gets wrong without being told.

## Layout

- `Sources/PerchCore`: Foundation only, builds and tests on Linux. Config (`perch.json`), display matching, frame math, shortcuts, validation, and `Agent`, which implements every command the CLI and the GUI run. It reaches windows only through the `WindowSystem` protocol, so the tests drive it with a fake (`Tests/PerchCoreTests/Fixtures.swift`).
- `Sources/PerchSystem`: the macOS side of those protocols. Accessibility (`MacWindowSystem`), displays (CoreGraphics), Carbon hot keys (`HotKeys`).
- `Sources/Perch`: the menu bar app. The socket server the CLI talks to, the config watcher, the Settings window, overlays, Sparkle.
- `cli/`: the `perch` command (TypeScript, [incur](https://github.com/wevm/incur), compiled with Bun into `Contents/Helpers/perch`). It only describes commands and passes inputs to the app; every check and write happens in `Agent`.
- `schema/perch.schema.json`: the file's JSON Schema. `SchemaTests` fails when Perch writes a key the schema lacks.

## Rules

- **One source of truth.** A command exists once, in `Agent.handle`. The Settings window and the menu call the same commands through the agent queue; the CLI sends them over the socket. Anything the GUI can do, the CLI can do, with the same name. A new GUI control needs its command in the same PR.
- **The app is the only writer of perch.json.** The CLI never opens the file. Writes are atomic and `0600`.
- **Accessibility calls stay off the main thread**, on the agent's serial queue, with a short messaging timeout. The main thread never waits on that queue (a hung app would freeze the menu bar). The GUI calls the agent asynchronously.
- **No event taps, no Input Monitoring.** Shortcuts are Carbon `RegisterEventHotKey`. macOS refuses Option-only and Shift-only shortcuts; `Shortcut` refuses them first with a clear message. Drag to snap (`DragSnap`) watches the left mouse button and modifier keys with a listen-only `NSEvent` global monitor, which needs no Input Monitoring; it finds the moving window through `CGWindowList`, not Accessibility, and moves it with `zones.drop` on the agent queue.
- **Coordinates are points, top-left origin** (AX and `CGDisplayBounds`), everywhere in PerchCore and perch.json. Convert to Cocoa coordinates only at the AppKit edge (`Coordinates`).
- **Errors are `PerchError` with a stable code and a hint** that names the command that fixes it. Agents read the code; don't rename codes.
- **Never touch real settings in tests.** Set `PERCH_HOME` to a temporary folder (`make test-live` does).
- **No network** beyond Sparkle's update check. No telemetry.

## Building

One Swift build at a time per Mac, always through make: `make test`, `make build`. The Makefile takes the same lock file as betterlink's, caps the compiler, and adds the Command Line Tools flags. Parallel builds ran a 24 GB Mac out of memory.

On Linux (cloud sessions, CI's `core` job) `swift test` and `make test-cli` run everything except the macOS targets. Their compile check is CI's `macos` job, and real window moves are `make test-live` on a test Mac.

## Testing

- PerchCore: `make test`. A bug fix adds its failing case in the same commit.
- CLI: `make test-cli`, against a stand-in socket.
- Live: `make test-live` on a logged-in Mac whose build has Accessibility. It opens its own window (never a real app's), drives it only through `perch`, and checks each move by reading the window back. Run it for any change to `PerchSystem`, the app, or how a frame is computed.

## The changelog

Release notes come from git: `scripts/gen-changelog.py` reads the squash commits since the last `vX.Y.Z` tag, minus version bumps, Dependabot, and commits that only touch what release.yml's `paths-ignore` skips. So the PR title is the line. Write it for someone who uses Perch. A `Changelog: <line>` in the squash message replaces it; `Changelog: none` leaves a change out. Never add a CHANGELOG file.

## Releasing

Every merge to main that changes the app releases it (RELEASING.md). Never bump the version by hand except on purpose for a minor or major (`scripts/set-version.sh minor` in the PR).
