# Live test plan

What the Mac mini test runner does with a `claude/perch-live-*` branch. It
never touches real Perch settings: every step uses a fresh `PERCH_HOME`
(`mktemp -d`).

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed",
   including the ready-made position checks near the end.
3. Screenshots for visual review. Perch draws its own windows to PNGs (no
   Screen Recording permission needed) and quits:
   ```sh
   home=$(mktemp -d); chmod 700 "$home"; shots=$(mktemp -d)
   PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch --help >/dev/null
   PERCH_HOME="$home" PERCH_SNAPSHOT_DIR="$shots" dist/Perch.app/Contents/MacOS/Perch & app=$!
   sleep 4
   PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch positions presets add halves,maximize
   wait $app   # it quits by itself after the last picture (about 40 s)
   ls "$shots"
   ```
   If the app hasn't quit after 90 seconds, kill it and say so. Then put
   the PNGs on a branch for review, without touching this branch:
   ```sh
   sha=$(git rev-parse --short HEAD)
   tmp=$(mktemp -d); git worktree add --detach "$tmp" HEAD
   (cd "$tmp" && git checkout --orphan "claude/perch-shots-$sha" && git rm -rqf . &&
    cp "$shots"/*.png . && git add *.png && git commit -qm "Screenshots of $sha" &&
    git push -q origin "claude/perch-shots-$sha")
   git worktree remove --force "$tmp"
   ```
   Report the branch name and the list of files. Also look at a few
   yourself and say if any is blank, cut off, or has unreadable text.
4. Report pass or fail per step, with the output of anything that failed.
