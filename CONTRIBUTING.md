# Contributing to Paneler

## Toolchain

- macOS 15 or later on Apple silicon, with Xcode or the Command Line Tools (Swift 6).
- [Bun](https://bun.sh) 1.4.4 for the `paneler` command (`scripts/check-bun.sh` checks the release build's copy).
- Python 3 for the scripts.

PanelerCore and the CLI also build and test on Linux (Swift 6 and Bun), which is how CI keeps most of its minutes cheap.

## Build and test

```sh
make test        # PanelerCore's tests and the changelog script's own cases
make test-cli    # the paneler command, against a stand-in for the app
make build       # dist/Paneler.app, with the command inside
make test-live   # the built app moving a real window (below)
```

Run one build at a time per Mac. The Makefile waits for any other SwiftPM build it started (betterlink's included).

A build signed with a Developer ID certificate in your keychain keeps its Accessibility permission across rebuilds; the Makefile finds one by itself. Without one, the build is ad hoc signed and macOS asks again after each build.

## Never test against your real settings

Set `PANELER_HOME` to a temporary folder for anything you run by hand. The app, its socket and `paneler.json` all live there, Sparkle stays off, and a copy started this way runs beside your real Paneler without touching it:

```sh
export PANELER_HOME=$(mktemp -d)
dist/Paneler.app/Contents/MacOS/Paneler &
dist/Paneler.app/Contents/Helpers/paneler status
```

## The live test

`make test-live` builds the app, starts it under a temporary `PANELER_HOME`, opens a window of its own (`scripts/e2e-window.swift`) and drives it only through `paneler`: naming a display, adding positions and frames, snapping, cycling, anchors, minimum sizes, capture, hot key registration, file permissions, and an edit to `paneler.json` reaching the app. Every move is checked by reading the window back.

It needs a logged-in session and Accessibility allowed for `dist/Paneler.app`. If the permission is missing it stops with exit code 2 and says where to allow it. Runners can't grant that permission, so this runs on a test Mac, not in CI.

## Pull requests

Only the maintainer's account can open pull requests in this repository. For a bug or an idea, [open an issue](https://github.com/wkoutre/paneler/issues/new/choose); it helps just as much. The code is MIT licensed, so you can also fork it.

The rules each change follows:

- Squash-merged; the title becomes the release note (AGENTS.md, "The changelog").
- Every change goes through CI: `swift-test` (Linux core and CLI tests, plus the macOS build), `zizmor` (workflow security) and `tour`.
- A PR that changes the app or the command either changes `Tour/tour.json` or says why not on a `Tour:` line (AGENTS.md, "The tour"; docs/tour.md).
- Actions are pinned to commit SHAs, every job declares its permissions, and Dependabot proposes updates after a week's cooldown.

## License

By contributing you agree your work is released under the MIT license.
