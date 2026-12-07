# Live test plan

What the Mac mini test runner does with a `claude/perch-live-*` branch. It
never touches real Perch settings: every step uses a fresh `PERCH_HOME`
(`mktemp -d`), and nothing here changes BetterTouchTool.

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed."
   The BetterTouchTool checks near the end import a preset file the script
   writes, snap the test window into each imported spot and read it back.
3. If BetterTouchTool is installed and running on this Mac (`pgrep -x BetterTouchTool`):
   ```sh
   home=$(mktemp -d); chmod 700 "$home"
   PERCH_HOME="$home" dist/Perch.app/Contents/MacOS/Perch & app=$!
   sleep 3
   time PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch import btt --dry-run --json
   kill $app; rm -rf "$home"
   ```
   Record how many spots it would import and every skipped item with its
   reason. A macOS prompt asking whether the terminal may control
   BetterTouchTool is expected the first time; leave it unanswered. With the
   prompt open the command must give up on its own after about 60 seconds
   with BTT_UNAVAILABLE and a hint naming Privacy & Security › Automation,
   and no `osascript` may be left running afterwards (`pgrep -x osascript`).
   If BetterTouchTool isn't installed, say so.
4. Report pass or fail per step, with the output of anything that failed.
