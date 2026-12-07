# Live test plan

What the Mac mini test runner does with a `claude/perch-live-*` branch. It
never touches real Perch settings: every step uses a fresh `PERCH_HOME`
(`mktemp -d`).

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed",
   including the two `doctor` checks.
3. With the build from step 2 and a fresh PERCH_HOME, run the real app and
   `perch doctor --json` through the dist command:
   ```sh
   home=$(mktemp -d); chmod 700 "$home"
   PERCH_HOME="$home" dist/Perch.app/Contents/MacOS/Perch & app=$!
   sleep 3
   PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch doctor --json
   PATH=/usr/bin:/bin PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch doctor --json
   kill $app; rm -rf "$home"
   ```
   Expect `ok: true`, accessibility ok, and a `login` and a `command` check.
   The second run leaves ~/.local/bin off PATH: if ~/.local/bin/perch exists
   and points at this build, its `command` check must say ~/.local/bin isn't
   on PATH. Paste both outputs. Don't run `perch command install` or
   `perch login set` (they change this Mac).
4. Report pass or fail per step, with the output of anything that failed.
