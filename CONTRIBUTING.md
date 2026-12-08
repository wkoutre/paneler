# Contributing to Perch

## Toolchain

- macOS 15 or later on Apple silicon, with Xcode or the Command Line Tools (Swift 6).
- [Bun](https://bun.sh) 1.4.4 for the `perch` command (`scripts/check-bun.sh` checks the release build's copy).
- Python 3 for the scripts.

PerchCore and the CLI also build and test on Linux (Swift 6 and Bun), which is how CI keeps most of its minutes cheap.

## Build and test

```sh
make test        # PerchCore's tests and the changelog script's own cases
make test-cli    # the perch command, against a stand-in for the app
make build       # dist/Perch.app, with the command inside
make test-live   # the built app moving a real window (below)
```

Run one build at a time per Mac. The Makefile waits for any other SwiftPM build it started (betterlink's included).

A build signed with a Developer ID certificate in your keychain keeps its Accessibility permission across rebuilds; the Makefile finds one by itself. Without one, the build is ad hoc signed and macOS asks again after each build.

## Never test against your real settings

Set `PERCH_HOME` to a temporary folder for anything you run by hand. The app, its socket and `perch.json` all live there, Sparkle stays off, and a copy started this way runs beside your real Perch without touching it:

```sh
export PERCH_HOME=$(mktemp -d)
dist/Perch.app/Contents/MacOS/Perch &
dist/Perch.app/Contents/Helpers/perch status
```

## The live test

`make test-live` builds the app, starts it under a temporary `PERCH_HOME`, opens a window of its own (`scripts/e2e-window.swift`) and drives it only through `perch`: naming a display, adding positions and frames, snapping, cycling, anchors, minimum sizes, capture, hot key registration, file permissions, and an edit to `perch.json` reaching the app. Every move is checked by reading the window back.

It needs a logged-in session and Accessibility allowed for `dist/Perch.app`. If the permission is missing it stops with exit code 2 and says where to allow it. Runners can't grant that permission, so this runs on a test Mac, not in CI.

## Pull requests

- Squash-merged; the title becomes the release note (AGENTS.md, "The changelog").
- Every change goes through CI: `swift-test` (Linux core and CLI tests, plus the macOS build), `zizmor` (workflow security) and `tour`.
- A PR that changes the app or the command either changes `Tour/tour.json` or says why not on a `Tour:` line (AGENTS.md, "The tour"; docs/tour.md).
- Actions are pinned to commit SHAs, every job declares its permissions, and Dependabot proposes updates after a week's cooldown.

## License

By contributing you agree your work is released under the MIT license.
