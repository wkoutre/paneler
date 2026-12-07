# Live test plan

What the Mac mini test runner does with a `claude/perch-live-*` branch. It
never touches real Perch settings: every step uses a fresh `PERCH_HOME`
(`mktemp -d`).

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed".
3. A Perch 0.1 file still loads: write
   `{"version":1,"displays":{},"spots":[{"id":"left","name":"Left","frames":[]}]}`
   to `$home/perch.json` (`chmod 600`) in a fresh PERCH_HOME, start
   `dist/Perch.app/Contents/MacOS/Perch` with that PERCH_HOME, and run
   `perch positions list --json` through `dist/Perch.app/Contents/Helpers/perch`
   (PERCH_NO_LAUNCH=1). Expect one position, `left`. Then
   `perch positions rename left --name Lefty` and check perch.json now says
   `"positions"` and no longer `"spots"`. Kill the app, remove the folder.
4. Report pass or fail per step, with the output of anything that failed.
