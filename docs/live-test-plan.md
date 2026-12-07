# Live test plan

What the Mac mini test runner does with a `claude/perch-live-*` branch. It
never touches real Perch settings: every step uses a fresh `PERCH_HOME`
(`mktemp -d`).

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed",
<<<<<<< HEAD
   including the ready-made position and layout checks near the end. The
   layout checks move only the test window.
=======
   including the ready-made position checks near the end.
>>>>>>> origin/main
3. Screenshots for visual review. Perch draws its own windows to PNGs (no
   Screen Recording permission needed) and quits:
   ```sh
   home=$(mktemp -d); chmod 700 "$home"; shots=$(mktemp -d)
<<<<<<< HEAD
   p() { PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch "$@"; }
   PERCH_HOME="$home" PERCH_SNAPSHOT_DIR="$shots" dist/Perch.app/Contents/MacOS/Perch & app=$!
   sleep 3
   p positions presets add halves,maximize
   p displays name main --as desk --title "Desk display"
   # A made-up layout, so the Layouts page has a card to draw (no window moves).
   python3 scripts/seed-layout.py "$home/perch.json" desk
=======
   PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch --help >/dev/null
   PERCH_HOME="$home" PERCH_SNAPSHOT_DIR="$shots" dist/Perch.app/Contents/MacOS/Perch & app=$!
   sleep 4
   PERCH_HOME="$home" PERCH_NO_LAUNCH=1 dist/Perch.app/Contents/Helpers/perch positions presets add halves,maximize
>>>>>>> origin/main
   wait $app   # it quits by itself after the last picture (about 40 s)
   ls "$shots"
   ```
   If the app hasn't quit after 90 seconds, kill it and say so. Push
<<<<<<< HEAD
   nothing. Look at every PNG yourself and report, per file: anything
   blank, cut off, overlapping or clipped, text you can't read against its
   background, and any difference between the light and dark versions
   other than colour. Skip the capture and save-layout shots where they
   show real windows from this Mac.
=======
   nothing. Instead:
   - Look at every PNG yourself and report, per file: anything blank, cut
     off, overlapping or clipped, text you can't read against its
     background, and any difference between the light and dark versions
     other than colour.
   - Send these to me, each in its own message, as a JPEG at most 700 px on
     the long side, base64 on one line, starting `SHOT <name>:`:
     ```sh
     for n in settings-positions-light settings-positions-dark welcome-0-light capture-light settings-health-dark presets-light; do
       sips -s format jpeg -s formatOptions 55 -Z 700 "$shots/$n.png" --out "/tmp/$n.jpg" >/dev/null
       echo "SHOT $n: $(base64 -i /tmp/$n.jpg | tr -d '\n')" | wc -c   # must be under 60000
     done
     ```
     If one is over 60000 characters, use `-Z 560`. Skip the capture shot
     if it shows a real window from this Mac rather than the test window.
>>>>>>> origin/main
4. Report pass or fail per step, with the output of anything that failed.
