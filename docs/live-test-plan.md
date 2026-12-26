# Live test plan

What the Mac mini test runner does with a `claude/paneler-live-*` branch. It
never touches real Paneler settings: every step uses a fresh `PANELER_HOME`
(`mktemp -d`).

1. `make test` and `make test-cli`. Expect every test to pass.
2. `make build`, then `make test-live`. Expect "All live checks passed",
   including the ready-made position, layout and drag-to-snap checks near the end. The drag checks post real mouse drags of the test window's title bar (the pointer moves on screen while they run). The
   layout checks move only the test window. The `paneler ui` and keyboard
   hints checks press, click and type only in the test window's own button,
   field and checkbox (the test window comes to the front for the typing and
   the click, and the pointer moves for a moment). The folder jumping checks
   show an Open window, a Save window and a Save sheet in the test window
   (nothing is opened or saved), and open and close one Finder window on a
   temporary folder.
3. Screenshots for visual review. Paneler draws its own windows to PNGs (no
   Screen Recording permission needed) and quits:
   ```sh
   home=$(mktemp -d); chmod 700 "$home"; shots=$(mktemp -d)
   p() { PANELER_HOME="$home" PANELER_NO_LAUNCH=1 dist/Paneler.app/Contents/Helpers/paneler "$@"; }
   PANELER_HOME="$home" PANELER_SNAPSHOT_DIR="$shots" dist/Paneler.app/Contents/MacOS/Paneler & app=$!
   sleep 3
   p positions presets add halves,maximize
   p displays name main --as desk --title "Desk display"
   p zones add left-half    # so the Drop Zones page lists a drop zone
   # A made-up layout, so the Layouts page has a card to draw (no window moves).
   python3 scripts/seed-layout.py "$home/paneler.json" desk
   wait $app   # it quits by itself after the last picture (about 2 minutes)
   ls "$shots"; cat "$shots/fit.txt"
   ```
   Then the same again in a new `$home` and `$shots`, at the largest text
   size: `echo '{"textSize": "largest"}' > "$home/local.json"` before the
   app starts. And again with `"small"`.

   The Settings shots are at the window's smallest width with every
   position's places open. `fit.txt` must say "fits" on every line (each
   page, `layout-card-wide`, and each `save-layout-*` step, measured with a
   layout across three displays including a 7680x2160 ultrawide): a "too
   wide" line is laid out wider than its window and cut off (issue 14).
   If the app hasn't quit after 4 minutes, kill it and say so. Push
   nothing. Look at every PNG yourself and report, per file: anything
   blank, cut off, overlapping or clipped, text you can't read against its
   background, and any difference between the light and dark versions
   other than colour. Skip the capture shot where it shows a real window
   from this Mac (save-layout uses made-up windows).
4. Report pass or fail per step, with the output of anything that failed.
