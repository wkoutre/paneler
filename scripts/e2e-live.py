#!/usr/bin/env python3
"""The built Paneler.app moving a real window, driven only through the paneler
command, the way an agent drives it. `make test-live` runs it after a build.

It starts its own copy of dist/Paneler.app with PANELER_HOME set to a new
temporary folder (so it never reads or writes your real paneler.json, and its
Sparkle stays off), opens a window of its own (scripts/e2e-window.swift), and
checks what Paneler did by reading the window back.

Needs a logged-in Mac session and the Accessibility permission for the build
(System Settings > Privacy & Security > Accessibility). A build signed with a
Developer ID keeps that permission across rebuilds; an ad hoc one asks again
each time. Without it the test stops early and says so (exit code 2).
"""
import json
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "dist/Paneler.app"
PANELER = APP / "Contents/Helpers/paneler"
WINDOW_BIN = ROOT / ".build/paneler-e2e-window"
DRAG_BIN = ROOT / ".build/paneler-e2e-drag"
KEY_BIN = ROOT / ".build/paneler-e2e-key"
CLICK_BIN = ROOT / ".build/paneler-e2e-click"
TRACE_BIN = ROOT / ".build/paneler-e2e-trace"

sys.path.insert(0, str(ROOT / "scripts"))
import e2e_motion  # noqa: E402

failures = []


def check(name, ok, detail=""):
    print(("  ok    " if ok else "  FAIL  ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def paneler(*args, ok=True):
    r = subprocess.run([str(PANELER), *args, "--json"], capture_output=True, text=True, env=ENV, timeout=30)
    try:
        out = json.loads(r.stdout) if r.stdout.strip() else None
    except json.JSONDecodeError:
        out = r.stdout
    if ok and r.returncode != 0:
        raise SystemExit(f"paneler {' '.join(args)} failed ({r.returncode}): {r.stdout}{r.stderr}")
    return out if ok else (r.returncode, (r.stdout or "") + (r.stderr or ""))


def close(a, b, tol=2):
    return all(abs(a[k] - b[k]) <= tol for k in ("x", "y", "w", "h"))


def window_frame(wid):
    for w in paneler("windows", "list"):
        if w["id"] == wid:
            return w["frame"]
    raise SystemExit(f"window {wid} is gone")


home = Path(tempfile.mkdtemp(prefix="paneler-e2e-"))
os.chmod(home, 0o700)
ENV = {**os.environ, "PANELER_HOME": str(home), "PANELER_NO_LAUNCH": "1", "PANELER_TOUR": "off"}
procs = []
try:
    if not PANELER.exists():
        raise SystemExit("Build first: make build")
    WINDOW_BIN.parent.mkdir(exist_ok=True)
    subprocess.run(["swiftc", "-O", str(ROOT / "scripts/e2e-window.swift"), "-o", str(WINDOW_BIN)], check=True)
    subprocess.run(["swiftc", "-O", str(ROOT / "scripts/e2e-trace.swift"), "-o", str(TRACE_BIN)], check=True)
    # Each tool is one script plus the shared guard, compiled as one file
    # (swiftc allows top-level code only in a single-file program).
    guard = (ROOT / "scripts/e2e-guard.swift").read_text()
    for name, out in (("e2e-drag", DRAG_BIN), ("e2e-key", KEY_BIN), ("e2e-click", CLICK_BIN)):
        src = ROOT / f".build/paneler-{name}.swift"
        src.write_text(guard + "\n" + (ROOT / f"scripts/{name}.swift").read_text())
        subprocess.run(["swiftc", "-O", str(src), "-o", str(out)], check=True)

    print(f"Paneler from {APP}, settings in {home}")
    procs.append(subprocess.Popen([str(APP / "Contents/MacOS/Paneler")], env=ENV,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    for _ in range(50):
        if (home / "paneler.sock").exists():
            break
        time.sleep(0.2)
    status = paneler("status")
    check("the app answers on its socket in PANELER_HOME", status["settingsFolder"].startswith(str(home)) or
          Path(status["settingsFolder"]).resolve() == home.resolve(), status["settingsFolder"])
    if not status["accessibility"]:
        print("\nPaneler isn't allowed to move windows on this Mac: allow dist/Paneler.app in System Settings >"
              " Privacy & Security > Accessibility, then run again.")
        sys.exit(2)

    procs.append(subprocess.Popen([str(WINDOW_BIN)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))
    wid = None
    for _ in range(50):
        wins = paneler("windows", "list", "--app", "paneler-e2e-window")
        if wins:
            wid = wins[0]["id"]
            wpid = wins[0]["pid"]
            break
        time.sleep(0.2)
    check("lists the test window", wid is not None)
    if wid is None:
        raise SystemExit("The test window never appeared.")

    main = next(d for d in paneler("displays", "list") if d.get("main"))
    paneler("displays", "name", str(main["id"]), "--as", "e2e", "--title", "E2E display")
    named = [d for d in paneler("displays", "list") if d.get("key") == "e2e"]
    check("names the main display", len(named) == 1 and named[0]["id"] == main["id"])
    origin = main["frame"]
    vis = main["visibleFrame"]

    # paneler doctor: a working setup passes; a position with no frame here is named with its fix.
    doc = paneler("doctor")
    core = {c["id"]: c["status"] for c in doc["checks"] if c["id"] in ("accessibility", "config", "validation")}
    check("doctor passes a working setup", doc["ok"] and core == {"accessibility": "ok", "config": "ok", "validation": "ok"}, doc)
    paneler("positions", "add", "--name", "Doctor Gap", "--id", "doctor-gap")
    gaps = [c for c in paneler("doctor")["checks"] if c["id"] == "frames" and c["status"] == "warn"]
    check("doctor names a position with no frame on a connected display",
          any(c.get("command") == "paneler positions capture doctor-gap" for c in gaps), gaps)
    paneler("positions", "remove", "doctor-gap")

    # A command that goes away before its answer, and a number no screen has:
    # neither may end the app.
    app = procs[0]
    for pause in [0, 0.001, 0.005, 0.02] * 5:
        with socket.socket(socket.AF_UNIX) as s:
            s.connect(str(home / "paneler.sock"))
            s.sendall(b'{"command":"doctor","input":{}}\n')
            time.sleep(pause)
        time.sleep(0.1)
    check("an interrupted command leaves Paneler running", app.poll() is None, app.poll())
    far = paneler("zones", "hit", "--x", "1e19", "--y", "0")
    check("a point past every screen is answered", app.poll() is None and "No display" in (far.get("why") or ""), far)

    # A sync folder that goes away is said, is never written to, and is picked
    # up by itself when it's back. This Mac Only keeps what changed meanwhile.
    drive, away = home / "drive", home / "away"
    (drive / "Paneler").mkdir(parents=True)
    paneler("sync", "folder", str(drive / "Paneler"))
    paneler("positions", "add", "--name", "While Syncing", "--id", "while-syncing", "--shortcut", "ctrl+opt+cmd+f17")
    drive.rename(away)
    code, out = paneler("positions", "list", ok=False)
    check("a missing sync folder is an error", code != 0 and "SETTINGS_MISSING" in out, out)
    code, out = paneler("zones", "set", "--enabled", "on", ok=False)
    check("a change is refused while it's missing, and writes nothing", code != 0 and not drive.exists(), out)
    away.rename(drive)
    check("it works again when the folder is back", any(p["id"] == "while-syncing" for p in paneler("positions", "list")))
    paneler("sync", "reset")
    check("This Mac Only keeps what changed while syncing",
          any(p["id"] == "while-syncing" for p in paneler("positions", "list")) and (home / "paneler.json").exists())
    paneler("positions", "remove", "while-syncing")

    # A position with one frame, measured from the visible area's top-left.
    paneler("positions", "add", "--name", "E2E Left", "--id", "left", "--shortcut", "ctrl+opt+cmd+f18")
    paneler("positions", "frame", "set", "left", "--display", "e2e", "--x", "40", "--y", "30",
          "--w", "700", "--h", "450", "--area", "visible")
    want = {"x": vis["x"] + 40, "y": vis["y"] + 30, "w": 700, "h": 450}

    dry = paneler("snap", "left", "--window", str(wid), "--dry-run")
    check("dry run says where, without moving", close(dry["requested"], want) and not close(window_frame(wid), want),
          json.dumps(dry))

    moved = paneler("snap", "left", "--window", str(wid))
    check("snap reports the frame it asked for", close(moved["requested"], want), json.dumps(moved["requested"]))
    check("snap moves the window there", close(window_frame(wid), want), json.dumps(window_frame(wid)))
    check("snap reports the frame the window took", close(moved["actual"], window_frame(wid)))
    check("not clamped", moved["clamped"] is False)

    # Cycling: a second frame for the same display; snapping again moves on.
    # In the visible area: macOS keeps a window's top below the menu bar, so a
    # frame at the full display's top edge would land lower than asked.
    paneler("positions", "frame", "set", "left", "--display", "e2e", "--x", "0", "--y", "0",
          "--w", "500", "--h", "300", "--area", "visible", "--append")
    second = {"x": vis["x"], "y": vis["y"], "w": 500, "h": 300}
    paneler("snap", "left", "--window", str(wid))
    check("snapping again cycles to the next frame", close(window_frame(wid), second), json.dumps(window_frame(wid)))
    paneler("snap", "left", "--window", str(wid))
    check("and back to the first", close(window_frame(wid), want), json.dumps(window_frame(wid)))

    # Anchors: bottom-right corner, measured from the full display.
    paneler("move", "--window", str(wid), "--x", "10", "--y", "20", "--w", "400", "--h", "260",
          "--anchor", "bottom-right", "--display", "e2e")
    br = {"x": origin["x"] + origin["w"] - 10 - 400, "y": origin["y"] + origin["h"] - 20 - 260, "w": 400, "h": 260}
    check("move with a bottom-right anchor", close(window_frame(wid), br), json.dumps(window_frame(wid)))

    # The window's minimum size wins, and Paneler says so.
    clamped = paneler("move", "--window", str(wid), "--x", "50", "--y", "50", "--w", "100", "--h", "80", "--display", "e2e")
    check("a frame below the window's minimum size is reported as clamped", clamped["clamped"] is True, json.dumps(clamped))

    # Capture: where the window is now becomes a new position's frame.
    paneler("move", "--window", str(wid), "--x", "123", "--y", "77", "--w", "640", "--h", "420", "--display", "e2e")
    paneler("positions", "capture", "captured", "--window", str(wid), "--name", "Captured")
    paneler("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "300", "--h", "300", "--display", "e2e")
    paneler("snap", "captured", "--window", str(wid))
    check("a captured position puts the window back", close(window_frame(wid),
          {"x": origin["x"] + 123, "y": origin["y"] + 77, "w": 640, "h": 420}), json.dumps(window_frame(wid)))

    # Text size: saved for this Mac beside the settings, and the running app
    # keeps answering after it redraws at the largest and back.
    check("text size starts at the default", paneler("text-size", "get")["size"] == "default")
    for size, points in (("largest", 18), ("default", 13)):
        now = paneler("text-size", "set", "--size", size)
        check(f"text-size set --size {size}", now["size"] == size and now["points"] == points and paneler("text-size", "get")["size"] == size,
              json.dumps(now))

    # Snap animation: off by default (the window jumps); on, it glides there
    # in one motion at the display's rate and lands exactly.
    def traced_move(frame):
        """Moves the test window to `frame` (on the e2e display) while
        e2e-trace.swift records where the window server shows it."""
        start = window_frame(wid)
        trace = subprocess.Popen([str(TRACE_BIN), "--window", str(wid), "--seconds", "2"],
                                 stdout=subprocess.PIPE, text=True)
        trace.stdout.readline()  # ready
        began = time.monotonic()
        moved = paneler("move", "--window", str(wid), "--display", "e2e",
                        *[a for k in ("x", "y", "w", "h") for a in (f"--{k}", str(frame[k]))])
        took = time.monotonic() - began
        samples = [json.loads(line) for line in trace.stdout]
        trace.wait()
        end = {"x": origin["x"] + frame["x"], "y": origin["y"] + frame["y"], "w": frame["w"], "h": frame["h"]}
        return moved, took, e2e_motion.analyze(samples, start, end), end

    near = {"x": 60, "y": 80, "w": 420, "h": 300}
    far = {"x": 700, "y": 260, "w": 900, "h": 560}
    paneler("move", "--window", str(wid), "--display", "e2e", *[a for k in ("x", "y", "w", "h") for a in (f"--{k}", str(near[k]))])
    moved, took, motion, end = traced_move(far)
    check("animation is off by default: the window jumps", moved["animated"] is False and motion["frames"] <= 3 and motion["landed"],
          json.dumps(motion))
    status = paneler("animation", "set", "--enabled", "on", "--duration", "300", "--easing", "linear")
    check("animation set turns it on", status == {"enabled": True, "duration": 300, "easing": "linear"}, json.dumps(status))
    reduced = paneler("animation", "status").get("reduceMotion")
    for easing in ("linear", "ease-out"):
        paneler("animation", "set", "--easing", easing)
        for target in (near, far):  # shrinking and growing, both ways
            moved, took, motion, end = traced_move(target)
            name = f"{easing}, {'shrinking' if target is near else 'growing'}"
            print(f"        {name}: {json.dumps(motion)}, command took {took:.3f} s")
            if reduced:
                check(f"animation ({name}): Reduce Motion is on, so it jumps", motion["frames"] <= 3 and motion["landed"], json.dumps(motion))
                continue
            check(f"animation ({name}): says it glided", moved["animated"] is True, json.dumps(moved))
            check(f"animation ({name}): lands exactly", motion["landed"] and close(window_frame(wid), end), json.dumps(window_frame(wid)))
            check(f"animation ({name}): about 300 ms, start to finish", 0.25 <= motion["seconds"] <= 0.4 and took >= 0.28,
                  f"{motion['seconds']:.3f} s on screen, {took:.3f} s for the command")
            check(f"animation ({name}): at least 50 frames a second", motion["fps"] >= 50, f"{motion['fps']:.1f} fps")
            check(f"animation ({name}): never pauses (no two-step)", motion["longestGap"] < 0.05, f"{motion['longestGap'] * 1000:.0f} ms")
            check(f"animation ({name}): every edge moves one way only (no flicker)", motion["oneWay"], json.dumps(motion))
    paneler("animation", "set", "--enabled", "off")
    check("animation set --enabled off leaves the default", paneler("animation", "status")["enabled"] is False)

    # Hot keys registered with macOS.
    time.sleep(0.5)  # the app re-registers hot keys after each change to paneler.json
    left = next(c for c in paneler("shortcuts", "check") if c.get("position") == "left")
    check("the position's shortcut registered with macOS", left["problems"] == [] and left["keys"] == "⌃⌥⌘F18", json.dumps(left))

    # Errors keep their codes.
    code, text = paneler("snap", "nope", "--window", str(wid), ok=False)
    check("an unknown position fails with UNKNOWN_POSITION", code != 0 and "UNKNOWN_POSITION" in text, text)

    # The file: written by the app only, private, and valid.
    cfg = home / "paneler.json"
    mode = cfg.stat().st_mode & 0o777
    check("paneler.json is readable only by you", mode == 0o600, oct(mode))
    data = json.loads(cfg.read_text())
    check("paneler.json holds both positions and the display",
          {s["id"] for s in data["positions"]} == {"left", "captured"} and "e2e" in data["displays"])
    checked = paneler("config", "check")
    check("config check finds no problems", checked["ok"] and checked["problems"] == [], json.dumps(checked))

    # An edit to the file shows up in the app without a restart.
    data["positions"] = [s for s in data["positions"] if s["id"] != "captured"]
    tmp = cfg.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2))
    os.chmod(tmp, 0o600)
    tmp.replace(cfg)
    time.sleep(1)
    check("an edit to paneler.json reaches the app", [s["id"] for s in paneler("positions", "list")] == ["left"])

    # Preview draws and goes away by itself; it must not move the window.
    before = window_frame(wid)
    paneler("preview", "left", "--display", "e2e")
    check("preview moves nothing", close(window_frame(wid), before))

    # BetterTouchTool import: an exact frame, a half and a grid cycle, from a
    # preset file shaped like BetterTouchTool's export (docs.folivora.ai).
    exact = {"x": origin["x"] + 100, "y": origin["y"] + 120, "w": 800, "h": 500}
    ctrl_opt_cmd = 262144 + 524288 + 1048576

    def trigger(code, name, actions):
        return {"BTTTriggerType": 0, "BTTTriggerClass": "BTTTriggerTypeKeyboardShortcut", "BTTTriggerName": name,
                "BTTShortcutKeyCode": code, "BTTShortcutModifierKeys": ctrl_opt_cmd, "BTTActionsToExecute": actions}
    thirds = {"BTTMoveResizeVersion": 3, "BTTActiveOrHoveredWindow": 0, "BTTScreensToMove": 0, "BTTOriginDisplay": 1,
              "BTTPlacementMode": 1, "BTTGridColumns": 3, "BTTGridRows": 1, "BTTGridColumn": 2, "BTTGridRow": 1,
              "BTTGridColumnSpan": 1, "BTTGridRowSpan": 1, "BTTGridGap": 0, "BTTCycleSteps": "2/3, 1-2/3",
              "BTTUseVisibleFrame": 1}
    preset = {"BTTPresetName": "E2E", "BTTPresetContent": [{"BTTAppBundleIdentifier": "BT.G", "BTTTriggers": [
        trigger(64, "BTT Exact", [{"BTTPredefinedActionType": 446,
                                   "BTTGenericActionConfig": "{{%d, %d}, {800, 500}}" % (exact["x"], exact["y"])}]),
        trigger(80, "BTT Left", [{"BTTPredefinedActionType": 19}]),
        trigger(90, "BTT Thirds", [{"BTTPredefinedActionType": 251, "BTTActionMoveResizeConfig": json.dumps(thirds)}]),
        trigger(105, "BTT Next", [{"BTTPredefinedActionType": 47}]),
    ]}]}
    preset_file = home / "e2e.bttpreset"
    preset_file.write_text(json.dumps(preset))
    positions_before = [s["id"] for s in paneler("positions", "list")]
    dry = paneler("import", "btt", str(preset_file), "--dry-run")
    check("BTT import dry run finds 3 positions and the next-display shortcut, writing nothing",
          len(dry["imported"]) == 3 and dry["skipped"] == [] and [a["action"] for a in dry["shortcuts"]] == ["next-display"]
          and [s["id"] for s in paneler("positions", "list")] == positions_before
          and all(a.get("shortcut") is None for a in paneler("shortcuts", "list")),
          json.dumps(dry))
    done = paneler("import", "btt", str(preset_file))
    ids = {i["position"]["id"]: i["position"] for i in done["imported"]}
    check("BTT import adds the positions with their shortcuts",
          ids.get("btt-exact", {}).get("shortcut") == "ctrl+opt+cmd+f17" and set(ids) == {"btt-exact", "btt-left", "btt-thirds"},
          json.dumps(done))
    next_display = next(a for a in paneler("shortcuts", "list") if a["action"] == "next-display")
    check("BTT's Move Window to Next Monitor becomes the next-display shortcut",
          next_display.get("shortcut") == "ctrl+opt+cmd+f13", json.dumps(next_display))
    paneler("snap", "btt-exact", "--window", str(wid))
    check("an imported exact frame lands where BTT put it", close(window_frame(wid), exact), json.dumps(window_frame(wid)))
    paneler("snap", "btt-left", "--window", str(wid))
    half = {"x": vis["x"], "y": vis["y"], "w": round(vis["w"] / 2), "h": vis["h"]}
    check("an imported left half fills the visible area's left half", close(window_frame(wid), half), json.dumps(window_frame(wid)))
    paneler("snap", "btt-thirds", "--window", str(wid))
    third = {"x": vis["x"] + round(vis["w"] / 3), "y": vis["y"], "w": round(vis["w"] / 3), "h": vis["h"]}
    check("an imported grid cycle starts on its first cell", close(window_frame(wid), third), json.dumps(window_frame(wid)))
    paneler("snap", "btt-thirds", "--window", str(wid))
    two = {"x": vis["x"], "y": vis["y"], "w": round(vis["w"] * 2 / 3), "h": vis["h"]}
    check("and cycles to its next cell", close(window_frame(wid), two), json.dumps(window_frame(wid)))
    time.sleep(0.5)
    imported_keys = [c for c in paneler("shortcuts", "check") if (c.get("position") or "").startswith("btt-")]
    check("imported shortcuts register with macOS", len(imported_keys) == 3 and all(c["problems"] == [] for c in imported_keys),
          json.dumps(imported_keys))

    # Ready-made positions: percent frames for every display, press again for the next place.
    added = paneler("positions", "presets", "add", "halves,maximize")
    check("ready-made halves and maximize are added", {p["id"] for p in added["added"]} >=
          {"left-half", "right-half", "maximize", "center"}, json.dumps(added))
    paneler("snap", "maximize", "--window", str(wid))  # start from a place that isn't one of left half's
    paneler("snap", "left-half", "--window", str(wid))
    check("left half fills the visible area's left half", close(window_frame(wid), half), json.dumps(window_frame(wid)))
    paneler("snap", "left-half", "--window", str(wid))
    check("pressing left half again gives two thirds", close(window_frame(wid), two), json.dumps(window_frame(wid)))
    paneler("snap", "maximize", "--window", str(wid))
    check("maximize fills the visible area", close(window_frame(wid), vis), json.dumps(window_frame(wid)))
    time.sleep(0.5)
    ready_keys = [c for c in paneler("shortcuts", "check") if c.get("position") in ("left-half", "maximize")]
    check("ready-made shortcuts register with macOS", len(ready_keys) == 2 and all(c["problems"] == [] for c in ready_keys),
          json.dumps(ready_keys))

    # Layouts: only the test window, so no real app on this Mac moves.
    paneler("move", "--window", str(wid), "--x", "200", "--y", "90", "--w", "700", "--h", "480", "--display", "e2e")
    placed = window_frame(wid)
    saved = paneler("layouts", "save", "E2E Desk", "--apps", "paneler-e2e-window", "--shortcut", "ctrl+opt+cmd+f16")
    lw = saved["layout"]["windows"]
    check("a layout saves only the apps asked for", saved["created"] and len(lw) == 1 and lw[0]["display"] == "e2e", json.dumps(saved))
    check("the layout knows which Desktop the window is on", isinstance(lw[0].get("desktop"), int) and lw[0]["desktop"] >= 1,
          json.dumps(lw[0]))
    paneler("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "500", "--h", "400", "--display", "e2e")
    moved_away = window_frame(wid)
    dry = paneler("layouts", "apply", "e2e-desk", "--dry-run")
    check("layout dry run says where, without moving", len(dry["moved"]) == 1 and close(dry["moved"][0]["requested"], placed)
          and close(window_frame(wid), moved_away), json.dumps(dry))
    applied = paneler("layouts", "apply", "e2e-desk")
    check("applying the layout puts the window back", close(window_frame(wid), placed) and applied["missing"] == [],
          json.dumps(applied))
    # Updating a layout: a dry run says what changes and saves nothing, --new
    # refuses a name that's taken, --update replaces the windows.
    paneler("move", "--window", str(wid), "--x", "300", "--y", "150", "--w", "640", "--h", "420", "--display", "e2e")
    third = window_frame(wid)
    preview = paneler("layouts", "save", "e2e-desk", "--update", "--dry-run", "--apps", "paneler-e2e-window")
    moved = (preview.get("changes") or {}).get("moved", [])
    check("an update's dry run says the window moved", preview["dryRun"] and len(moved) == 1 and not preview["created"],
          json.dumps(preview))
    still = paneler("layouts", "apply", "e2e-desk", "--dry-run")
    check("a dry run saves nothing", close(still["moved"][0]["requested"], placed), json.dumps(still))
    code, text = paneler("layouts", "save", "E2E Desk", "--new", "--apps", "paneler-e2e-window", ok=False)
    check("--new refuses a layout that exists", code != 0 and "LAYOUT_EXISTS" in text, text)
    updated = paneler("layouts", "save", "e2e-desk", "--update", "--apps", "paneler-e2e-window")
    after = paneler("layouts", "apply", "e2e-desk", "--dry-run")
    check("--update saves where the window is now", not updated["created"] and close(after["moved"][0]["requested"], third)
          and updated["layout"]["shortcut"] == "ctrl+opt+cmd+f16", json.dumps(updated))
    time.sleep(0.5)
    layout_keys = [c for c in paneler("shortcuts", "check") if c.get("layout") == "e2e-desk"]
    check("the layout's shortcut registers with macOS", len(layout_keys) == 1 and layout_keys[0]["problems"] == [],
          json.dumps(layout_keys))
    code, text = paneler("positions", "shortcut", "set", "left", "ctrl+opt+cmd+f16", ok=False)
    check("a position can't take a layout's shortcut", code != 0 and "SHORTCUT_TAKEN" in text, text)
    paneler("layouts", "remove", "e2e-desk")
    check("a removed layout is gone", paneler("layouts", "list") == [])

    # Next / previous display: the window keeps its place and share of the screen.
    paneler("shortcuts", "set", "next-display", "ctrl+opt+cmd+f15")
    paneler("shortcuts", "set", "previous-display", "ctrl+opt+cmd+f14")
    paneler("shortcuts", "set", "save-layout", "ctrl+opt+cmd+f13")
    time.sleep(0.5)
    action_keys = [c for c in paneler("shortcuts", "check") if c.get("action")]
    check("next display, previous display and save layout shortcuts register with macOS",
          len(action_keys) == 3 and all(c["problems"] == [] for c in action_keys), json.dumps(action_keys))
    code, text = paneler("positions", "shortcut", "set", "left", "ctrl+opt+cmd+f15", ok=False)
    check("a position can't take an action's shortcut", code != 0 and "SHORTCUT_TAKEN" in text, text)
    screens = sorted((d for d in paneler("displays", "list") if d.get("connected")),
                     key=lambda d: (d["frame"]["x"], d["frame"]["y"]))
    if len(screens) < 2:
        code, text = paneler("move", "--window", str(wid), "--display", "next", ok=False)
        check("with one display, next display says so", code != 0 and "ONE_DISPLAY" in text, text)
    else:
        here = next(i for i, d in enumerate(screens) if d["id"] == main["id"])
        there = screens[(here + 1) % len(screens)]
        src, dst = main["visibleFrame"], there["visibleFrame"]
        paneler("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "50", "--h", "100",
              "--unit", "percent", "--area", "visible", "--display", "e2e")
        start = window_frame(wid)
        moved = paneler("move", "--window", str(wid), "--display", "next")
        sx, sy = dst["w"] / src["w"], dst["h"] / src["h"]
        want = {"x": round(dst["x"] + (start["x"] - src["x"]) * sx), "y": round(dst["y"] + (start["y"] - src["y"]) * sy),
                "w": round(start["w"] * sx), "h": round(start["h"] * sy)}
        check("next display keeps a left half a left half", close(window_frame(wid), want, tol=3) and moved["toDisplay"] == there["id"],
              json.dumps([window_frame(wid), want]))
        paneler("move", "--window", str(wid), "--display", "previous")
        check("previous display brings it back", close(window_frame(wid), start, tol=3), json.dumps([window_frame(wid), start]))
    paneler("shortcuts", "clear", "next-display")
    paneler("shortcuts", "clear", "previous-display")
    paneler("shortcuts", "clear", "save-layout")
    check("cleared action shortcuts are gone", all(a.get("shortcut") is None for a in paneler("shortcuts", "list")))

    # Drag to snap: real mouse drags of the test window's title bar.
    def drag_title_to(x, y, shift=False):
        f = window_frame(wid)
        args = [str(DRAG_BIN), str(f["x"] + f["w"] / 2), str(f["y"] + 12), str(x), str(y), "--pid", str(wpid)]
        # Refuses (exit 3, the test stops) rather than drag in another app's window.
        subprocess.run(args + (["--shift"] if shift else []), check=True)
        time.sleep(0.8)

    def park():
        paneler("move", "--window", str(wid), "--x", "300", "--y", "200", "--w", "600", "--h", "400", "--display", "e2e", "--area", "visible")

    zs = paneler("zones", "status")
    check("drag to snap is on by default, Shift shows zones", zs["enabled"] is True and zs["reveal"] == "shift", json.dumps(zs))
    tiling = zs.get("macOSTiling") or {}
    print(f"  (macOS's own tiling here: {json.dumps(tiling)})")
    full, vis = main["frame"], main["visibleFrame"]
    # macOS never tiles at the bottom edge, so it tests Paneler's edges whatever
    # Desktop & Dock says.
    paneler("zones", "edge", "set", "bottom", "bottom-half")
    bottom = {"x": vis["x"], "y": vis["y"] + round(vis["h"] / 2), "w": vis["w"], "h": vis["h"] - round(vis["h"] / 2)}
    hit = paneler("zones", "hit", "--x", str(full["x"] + full["w"] / 2), "--y", str(full["y"] + full["h"] - 1))
    check("zones hit names the bottom edge's position", (hit.get("hit") or {}).get("position") == "bottom-half", json.dumps(hit))
    park()
    drag_title_to(full["x"] + full["w"] / 2, full["y"] + full["h"] - 1)
    check("a window dropped at the bottom edge fills the bottom half", close(window_frame(wid), bottom, tol=3),
          json.dumps([window_frame(wid), bottom]))
    if not tiling.get("edges", True):
        park()
        drag_title_to(full["x"] + 1, full["y"] + full["h"] / 2)
        left = {"x": vis["x"], "y": vis["y"], "w": round(vis["w"] / 2), "h": vis["h"]}
        check("a window dropped at the left edge fills the left half", close(window_frame(wid), left, tol=3),
              json.dumps([window_frame(wid), left]))
    paneler("zones", "edge", "set", "bottom", "off")
    park()
    drag_title_to(full["x"] + full["w"] / 2, full["y"] + full["h"] - 1)
    dropped = window_frame(wid)
    check("with the edge off, the window stays where it was let go", not close(dropped, bottom, tol=3), json.dumps(dropped))

    paneler("positions", "add", "--name", "E2E Zone", "--id", "e2e-zone")
    zone = {"x": vis["x"] + 100, "y": vis["y"] + 120, "w": 700, "h": 450}
    paneler("positions", "frame", "set", "e2e-zone", "--display", "e2e", "--x", "100", "--y", "120", "--w", "700", "--h", "450", "--area", "visible")
    paneler("zones", "add", "e2e-zone")
    inside = (zone["x"] + zone["w"] / 2 + 40, zone["y"] + zone["h"] / 2 + 30)
    park()
    drag_title_to(*inside)
    check("without Shift a drop zone doesn't take the window", not close(window_frame(wid), zone, tol=3), json.dumps(window_frame(wid)))
    park()
    drag_title_to(*inside, shift=True)
    check("with Shift held, a window dropped on a zone fills it", close(window_frame(wid), zone, tol=3),
          json.dumps([window_frame(wid), zone]))
    paneler("zones", "set", "--enabled", "off")
    park()
    drag_title_to(*inside, shift=True)
    check("with drag to snap off, nothing snaps", not close(window_frame(wid), zone, tol=3), json.dumps(window_frame(wid)))
    paneler("zones", "set", "--enabled", "on")
    paneler("zones", "remove", "e2e-zone")
    paneler("positions", "remove", "e2e-zone")

    # Dragging a snapped window away gives it back its old size, under the pointer.
    def drag_by(dx, dy):
        f = window_frame(wid)
        grab = (f["w"] / 2, 12)
        start = (f["x"] + grab[0], f["y"] + grab[1])
        drop = (start[0] + dx, start[1] + dy)
        subprocess.run([str(DRAG_BIN), str(start[0]), str(start[1]), str(drop[0]), str(drop[1]), "--pid", str(wpid)], check=True)
        time.sleep(0.8)
        return f, grab, drop

    def snap_big():
        paneler("move", "--window", str(wid), "--x", "200", "--y", "150", "--w", "910", "--h", "570", "--display", "e2e", "--area", "visible")

    check("restoring a snapped window's size on drag is on by default", paneler("zones", "status")["restore"] is True)
    park()
    paneler("windows", "restore", "--window", str(wid), ok=False)
    snap_big()
    remembered = paneler("windows", "restore", "--window", str(wid), "--dry-run")["requested"]
    check("windows restore --dry-run names the size from before the snap", not close(remembered, window_frame(wid), tol=3),
          json.dumps([remembered, window_frame(wid)]))
    before, grab, drop = drag_by(150, 100)
    after = window_frame(wid)
    check("dragging a snapped window away gives it its old size back",
          abs(after["w"] - remembered["w"]) <= 3 and abs(after["h"] - remembered["h"]) <= 3, json.dumps([after, remembered]))
    share = grab[0] / before["w"]
    check("the restored window stays under the pointer, at the same share across",
          abs(after["x"] + share * after["w"] - drop[0]) <= 4 and abs(after["y"] + grab[1] - drop[1]) <= 4,
          json.dumps([after, drop, share]))
    gone = paneler("windows", "restore", "--window", str(wid), ok=False)
    check("once restored, the window is no longer snapped", gone[0] != 0 and "NOT_SNAPPED" in gone[1], str(gone))
    paneler("zones", "set", "--restore", "off")
    snap_big()
    drag_by(150, 100)
    kept = window_frame(wid)
    check("with restore off, a dragged snapped window keeps its size",
          abs(kept["w"] - 910) <= 3 and abs(kept["h"] - 570) <= 3, json.dumps(kept))
    paneler("zones", "set", "--restore", "on")
    paneler("windows", "restore", "--window", str(wid), ok=False)

    # The tour: what this Mac has seen lives in PANELER_HOME, written only by the app.
    t = paneler("tour", "status")
    check("a new Mac starts before the first run", t["welcomed"] is False and t["showsNext"] == "welcome", json.dumps(t)[:200])
    paneler("tour", "done")
    t = paneler("tour", "status")
    check("tour done finishes the first run and leaves nothing new", t["welcomed"] is True and t["new"] == [], json.dumps(t)[:200])
    tour_file = Path(paneler("config", "path")["local"]) / "tour.json"
    check("the tour file is readable only by you", tour_file.exists() and tour_file.stat().st_mode & 0o777 == 0o600, str(tour_file))
    paneler("tour", "reset", "--step", "auto-update")
    t = paneler("tour", "status")
    check("resetting a step brings it back as new", t["new"] == ["auto-update"] and t["showsNext"] == "new", json.dumps(t["new"]))
    shown = paneler("tour", "new")
    check("tour new opens What's New", shown["shown"] is True, json.dumps(shown))
    code, text = paneler("tour", "done", "--step", "no-such-step", ok=False)
    check("an unknown step is refused with BAD_INPUT", code != 0 and "BAD_INPUT" in text, text)

    # Other apps' controls (`paneler ui`) and keyboard hints, on the test window's own controls.
    def controls():
        return {c["label"]: c for c in paneler("ui", "list", "--window", str(wid))["controls"]}

    def title():
        return next(w["title"] for w in paneler("windows", "list", "--app", "paneler-e2e-window") if w["id"] == wid)

    listed = paneler("ui", "list", "--window", str(wid))
    found = {c["label"]: c["kind"] for c in listed["controls"]}
    check("ui list finds the test window's button, field and checkbox",
          found.get("Press Me") == "button" and found.get("Notes") == "text-field" and found.get("Remember") == "checkbox",
          json.dumps(found))
    check("ui list reads the window in under a second", listed["ms"] < 1000, listed["ms"])
    print(f"        (read {len(listed['controls'])} controls in {listed['ms']} ms)")
    pressed = paneler("ui", "press", "Press Me", "--window", str(wid))
    time.sleep(0.2)
    check("ui press presses a button by its label", pressed["how"] == "press" and title() == "paneler-e2e pressed", title())
    paneler("ui", "press", controls()["Reset"]["id"])
    time.sleep(0.2)
    check("ui press takes an id from ui list", title() == "paneler-e2e", title())
    paneler("ui", "press", "Remember", "--window", str(wid))
    time.sleep(0.2)
    check("ui press ticks a checkbox", controls()["Remember"].get("value") == "1", json.dumps(controls().get("Remember")))
    typed = paneler("ui", "type", "hello e2e", "--into", "Notes", "--window", str(wid))
    time.sleep(0.3)
    check("ui type types into a field", controls()["Notes"].get("value") == "hello e2e" and typed["characters"] == 9,
          json.dumps(controls().get("Notes")))
    paneler("ui", "press", "Press Me", "--click", "--window", str(wid))
    time.sleep(0.3)
    check("ui press --click clicks with the mouse", title() == "paneler-e2e pressed", title())
    code, text = paneler("ui", "press", "No Such Button", "--window", str(wid), ok=False)
    check("an unknown control is refused with NO_CONTROL", code != 0 and "NO_CONTROL" in text, text)
    code, text = paneler("ui", "press", "Paneler", "--app", "System Settings", ok=False)
    check("System Settings is never pressed in", code != 0 and ("PROTECTED_APP" in text or "NO_WINDOW" in text), text)

    # Keyboard hints: labels go to enabled controls in reading order (HintLabels.alphabet).
    paneler("ui", "press", "Reset", "--window", str(wid))
    time.sleep(0.2)
    enabled = [c for c in paneler("ui", "list", "--window", str(wid))["controls"] if c["enabled"]]
    ordered = sorted(enabled, key=lambda c: (c["frame"]["y"], c["frame"]["x"], c["id"]))
    rows = []
    for c in ordered:  # the reading order's rows: tops within 4 points
        if rows and abs(rows[-1][0]["frame"]["y"] - c["frame"]["y"]) <= 4:
            rows[-1].append(c)
        else:
            rows.append([c])
    ordered = [c for row in rows for c in sorted(row, key=lambda c: (c["frame"]["x"], c["id"]))]
    alphabet = "ASDFJKLGHEWRUIOQTYPCMVNXBZ"
    label = alphabet[[c["label"] for c in ordered].index("Press Me")] if len(ordered) <= 26 else None
    subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
    shown = paneler("ui", "hints", "--window", str(wid))
    time.sleep(1.0)
    if label:
        # Refuses (exit 3) unless the keys can only reach the hints or the test window.
        subprocess.run([str(KEY_BIN), label, "--pid", str(wpid), "--also", str(procs[0].pid)], check=True)
        time.sleep(0.5)
    check("keyboard hints: typing a label in lower case clicks its control", shown["shown"] is True and label is not None and title() == "paneler-e2e pressed",
          f"label {label}, title {title()}")

    # Folder jumping: macOS's own Open and Save windows, shown by the test
    # window, and a Finder window on a folder of the test's own.
    helper = next(p for p in procs if p.args == [str(WINDOW_BIN)])

    def tell(line):
        helper.stdin.write(line + "\n")
        helper.stdin.flush()

    def same(a, b):
        """One folder, however the path is written (/var or /private/var, é as one character or two)."""
        return os.path.exists(a) and os.path.samefile(a, b)

    def where(want):
        """The folder the Open or Save window is in, once it is `want` or after 3 s."""
        for _ in range(30):
            tell("where")
            got = helper.stdout.readline().strip()
            if same(got, want):
                break
            time.sleep(0.1)
        return got

    # The focused window, whatever its kind: a tool panel, one with no title
    # bar, and a sheet (its window moves). Only while the test window's app is in front.
    for kind, frame in (("panel", (300, 200, 400, 300)), ("borderless", (340, 240, 420, 320)), ("sheet", (200, 150, 800, 560))):
        subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
        tell(kind)
        time.sleep(1.2)
        now = paneler("windows", "focused")
        if now["pid"] != wpid:
            check(f"a focused {kind} moves", False, "the test window's app isn't in front")
        else:
            x, y, w, h = frame
            code, out = paneler("move", "--x", str(x), "--y", str(y), "--w", str(w), "--h", str(h), "--display", "e2e", ok=False)
            after = paneler("windows", "focused")
            want = {"x": origin["x"] + x, "y": origin["y"] + y, "w": w, "h": h}
            check(f"a focused {kind} moves", code == 0 and after["pid"] == wpid and close(after["frame"], want)
                  and (after["id"] == wid) == (kind == "sheet"), json.dumps([now, out, after]))
            code, out = paneler("move", "--window", str(after["id"]), "--x", str(x + 30), "--y", str(y + 30), "--w", str(w), "--h", str(h),
                                "--display", "e2e", ok=False)
            check(f"and the {kind}'s window moves by its id", code == 0 and close(paneler("windows", "focused")["frame"],
                  {**want, "x": want["x"] + 30, "y": want["y"] + 30}), out)
        tell("cancel" if kind == "sheet" else "hide")
        time.sleep(0.6)

    folders = Path(tempfile.mkdtemp(prefix="paneler-folders-")).resolve()
    targets = [folders / n for n in ("Plain", "With space and é", "Finder one")]
    for t in targets:
        t.mkdir()
        (t / "a file.txt").write_text("e2e")
    fs = paneler("folders", "status")
    check("folder jumping is off by default", fs["enabled"] is False and fs["finderClick"] is True, json.dumps(fs)[:300])
    code, text = paneler("folders", "jump", str(targets[0]), "--app", "paneler-e2e-window", ok=False)
    check("a jump with no Open or Save window is refused with NO_DIALOG", code != 0 and "NO_DIALOG" in text, text)
    for kind in ("open", "save", "sheet"):
        subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
        tell(kind)
        time.sleep(1.2)
        times = []
        for t in targets[:2]:
            began = time.time()
            jumped = paneler("folders", "jump", str(t), "--app", "paneler-e2e-window")
            times.append(round((time.time() - began) * 1000))
            got = where(str(t))
            check(f"folders jump sends the {kind} window to “{t.name}”", same(got, t) and jumped["confirmed"] is True, json.dumps([got, jumped]))
        print(f"        ({kind}: {times} ms, the command included)")
        tell("cancel")
        time.sleep(0.6)

    def finder_windows():
        return {w["id"] for w in paneler("windows", "list", "--app", "com.apple.finder")}

    finder_id = None
    finder_before = finder_windows()
    try:
        subprocess.run(["open", "-a", "Finder", str(targets[2])], check=True)
        for _ in range(30):
            time.sleep(0.2)
            hits = [f for f in paneler("folders", "status")["finder"] if same(f["path"], targets[2])]
            if hits:
                finder_id = hits[0]["window"]
                break
        check("folders status names the folder a Finder window shows", finder_id is not None, json.dumps(paneler("folders", "status"))[:600])
        if finder_id is not None:
            paneler("move", "--window", str(finder_id), "--x", "50", "--y", "0", "--w", "50", "--h", "60", "--unit", "percent",
                    "--area", "visible", "--display", "e2e")
            paneler("move", "--window", str(wid), "--x", "0", "--y", "60", "--w", "30", "--h", "35", "--unit", "percent",
                    "--area", "visible", "--display", "e2e")
            subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
            tell("sheet")
            time.sleep(1.2)
            paneler("folders", "jump", "--finder-window", str(finder_id), "--app", "paneler-e2e-window")
            check("folders jump --finder-window goes to that window's folder", same(where(str(targets[2])), targets[2]))
            paneler("folders", "jump", str(targets[0]), "--app", "paneler-e2e-window")
            f = window_frame(finder_id)
            spot = [str(f["x"] + f["w"] - 60), str(f["y"] + f["h"] - 70)]
            click = [str(CLICK_BIN), *spot, "--window", str(finder_id)]
            subprocess.run(click, check=True)
            time.sleep(1.5)
            tell("where")
            check("with folder jumping off, clicking Finder does nothing", same(helper.stdout.readline().strip(), targets[0]))
            paneler("folders", "set", "--enabled", "on")
            subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
            time.sleep(0.5)
            subprocess.run(click, check=True)
            got = where(str(targets[2]))
            check("clicking a Finder window sends the Save window to its folder", same(got, targets[2]), got)
            # An app busy for a moment looks like one with no window to send.
            paneler("folders", "jump", str(targets[0]), "--app", "paneler-e2e-window")
            subprocess.run([str(KEY_BIN), "--front", "--pid", str(wpid)], check=True)
            time.sleep(0.5)
            tell("stall")
            subprocess.run(click, check=True)
            got = where(str(targets[2]))
            check("the click still works while the app is too busy to answer", same(got, targets[2]), got)
            recent = [r["path"] for r in paneler("folders", "status")["recent"]]
            check("recent folders list the jumps, newest first", same(recent[0], targets[2]) and len(recent) == len(set(recent)), json.dumps(recent))
            paneler("folders", "forget")
            check("folders forget clears them", paneler("folders", "status")["recent"] == [])
            tell("cancel")
    finally:
        for opened in finder_windows() - finder_before:
            subprocess.run([str(CLICK_BIN), "--close", "--window", str(opened)])
        subprocess.run(["rm", "-rf", str(folders)])
finally:
    for p in reversed(procs):
        p.terminate()
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
    subprocess.run(["rm", "-rf", str(home)])

print()
if failures:
    print(f"{len(failures)} live check(s) failed: " + ", ".join(failures))
    sys.exit(1)
print("All live checks passed.")
