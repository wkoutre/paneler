#!/usr/bin/env python3
"""The built Perch.app moving a real window, driven only through the perch
command, the way an agent drives it. `make test-live` runs it after a build.

It starts its own copy of dist/Perch.app with PERCH_HOME set to a new
temporary folder (so it never reads or writes your real perch.json, and its
Sparkle stays off), opens a window of its own (scripts/e2e-window.swift), and
checks what Perch did by reading the window back.

Needs a logged-in Mac session and the Accessibility permission for the build
(System Settings > Privacy & Security > Accessibility). A build signed with a
Developer ID keeps that permission across rebuilds; an ad hoc one asks again
each time. Without it the test stops early and says so (exit code 2).
"""
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "dist/Perch.app"
PERCH = APP / "Contents/Helpers/perch"
WINDOW_BIN = ROOT / ".build/perch-e2e-window"
DRAG_BIN = ROOT / ".build/perch-e2e-drag"

failures = []


def check(name, ok, detail=""):
    print(("  ok    " if ok else "  FAIL  ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


def perch(*args, ok=True):
    r = subprocess.run([str(PERCH), *args, "--json"], capture_output=True, text=True, env=ENV, timeout=30)
    try:
        out = json.loads(r.stdout) if r.stdout.strip() else None
    except json.JSONDecodeError:
        out = r.stdout
    if ok and r.returncode != 0:
        raise SystemExit(f"perch {' '.join(args)} failed ({r.returncode}): {r.stdout}{r.stderr}")
    return out if ok else (r.returncode, (r.stdout or "") + (r.stderr or ""))


def close(a, b, tol=2):
    return all(abs(a[k] - b[k]) <= tol for k in ("x", "y", "w", "h"))


def window_frame(wid):
    for w in perch("windows", "list"):
        if w["id"] == wid:
            return w["frame"]
    raise SystemExit(f"window {wid} is gone")


home = Path(tempfile.mkdtemp(prefix="perch-e2e-"))
os.chmod(home, 0o700)
ENV = {**os.environ, "PERCH_HOME": str(home), "PERCH_NO_LAUNCH": "1", "PERCH_TOUR": "off"}
procs = []
try:
    if not PERCH.exists():
        raise SystemExit("Build first: make build")
    WINDOW_BIN.parent.mkdir(exist_ok=True)
    subprocess.run(["swiftc", "-O", str(ROOT / "scripts/e2e-window.swift"), "-o", str(WINDOW_BIN)], check=True)
    subprocess.run(["swiftc", "-O", str(ROOT / "scripts/e2e-drag.swift"), "-o", str(DRAG_BIN)], check=True)

    print(f"Perch from {APP}, settings in {home}")
    procs.append(subprocess.Popen([str(APP / "Contents/MacOS/Perch")], env=ENV,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    for _ in range(50):
        if (home / "perch.sock").exists():
            break
        time.sleep(0.2)
    status = perch("status")
    check("the app answers on its socket in PERCH_HOME", status["settingsFolder"].startswith(str(home)) or
          Path(status["settingsFolder"]).resolve() == home.resolve(), status["settingsFolder"])
    if not status["accessibility"]:
        print("\nPerch isn't allowed to move windows on this Mac: allow dist/Perch.app in System Settings >"
              " Privacy & Security > Accessibility, then run again.")
        sys.exit(2)

    procs.append(subprocess.Popen([str(WINDOW_BIN)], stdin=subprocess.PIPE))
    wid = None
    for _ in range(50):
        wins = perch("windows", "list", "--app", "perch-e2e-window")
        if wins:
            wid = wins[0]["id"]
            break
        time.sleep(0.2)
    check("lists the test window", wid is not None)
    if wid is None:
        raise SystemExit("The test window never appeared.")

    main = next(d for d in perch("displays", "list") if d.get("main"))
    perch("displays", "name", str(main["id"]), "--as", "e2e", "--title", "E2E display")
    named = [d for d in perch("displays", "list") if d.get("key") == "e2e"]
    check("names the main display", len(named) == 1 and named[0]["id"] == main["id"])
    origin = main["frame"]
    vis = main["visibleFrame"]

    # perch doctor: a working setup passes; a position with no frame here is named with its fix.
    doc = perch("doctor")
    core = {c["id"]: c["status"] for c in doc["checks"] if c["id"] in ("accessibility", "config", "validation")}
    check("doctor passes a working setup", doc["ok"] and core == {"accessibility": "ok", "config": "ok", "validation": "ok"}, doc)
    perch("positions", "add", "--name", "Doctor Gap", "--id", "doctor-gap")
    gaps = [c for c in perch("doctor")["checks"] if c["id"] == "frames" and c["status"] == "warn"]
    check("doctor names a position with no frame on a connected display",
          any(c.get("command") == "perch positions capture doctor-gap" for c in gaps), gaps)
    perch("positions", "remove", "doctor-gap")

    # A position with one frame, measured from the visible area's top-left.
    perch("positions", "add", "--name", "E2E Left", "--id", "left", "--shortcut", "ctrl+opt+cmd+f18")
    perch("positions", "frame", "set", "left", "--display", "e2e", "--x", "40", "--y", "30",
          "--w", "700", "--h", "450", "--area", "visible")
    want = {"x": vis["x"] + 40, "y": vis["y"] + 30, "w": 700, "h": 450}

    dry = perch("snap", "left", "--window", str(wid), "--dry-run")
    check("dry run says where, without moving", close(dry["requested"], want) and not close(window_frame(wid), want),
          json.dumps(dry))

    moved = perch("snap", "left", "--window", str(wid))
    check("snap reports the frame it asked for", close(moved["requested"], want), json.dumps(moved["requested"]))
    check("snap moves the window there", close(window_frame(wid), want), json.dumps(window_frame(wid)))
    check("snap reports the frame the window took", close(moved["actual"], window_frame(wid)))
    check("not clamped", moved["clamped"] is False)

    # Cycling: a second frame for the same display; snapping again moves on.
    # In the visible area: macOS keeps a window's top below the menu bar, so a
    # frame at the full display's top edge would land lower than asked.
    perch("positions", "frame", "set", "left", "--display", "e2e", "--x", "0", "--y", "0",
          "--w", "500", "--h", "300", "--area", "visible", "--append")
    second = {"x": vis["x"], "y": vis["y"], "w": 500, "h": 300}
    perch("snap", "left", "--window", str(wid))
    check("snapping again cycles to the next frame", close(window_frame(wid), second), json.dumps(window_frame(wid)))
    perch("snap", "left", "--window", str(wid))
    check("and back to the first", close(window_frame(wid), want), json.dumps(window_frame(wid)))

    # Anchors: bottom-right corner, measured from the full display.
    perch("move", "--window", str(wid), "--x", "10", "--y", "20", "--w", "400", "--h", "260",
          "--anchor", "bottom-right", "--display", "e2e")
    br = {"x": origin["x"] + origin["w"] - 10 - 400, "y": origin["y"] + origin["h"] - 20 - 260, "w": 400, "h": 260}
    check("move with a bottom-right anchor", close(window_frame(wid), br), json.dumps(window_frame(wid)))

    # The window's minimum size wins, and Perch says so.
    clamped = perch("move", "--window", str(wid), "--x", "50", "--y", "50", "--w", "100", "--h", "80", "--display", "e2e")
    check("a frame below the window's minimum size is reported as clamped", clamped["clamped"] is True, json.dumps(clamped))

    # Capture: where the window is now becomes a new position's frame.
    perch("move", "--window", str(wid), "--x", "123", "--y", "77", "--w", "640", "--h", "420", "--display", "e2e")
    perch("positions", "capture", "captured", "--window", str(wid), "--name", "Captured")
    perch("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "300", "--h", "300", "--display", "e2e")
    perch("snap", "captured", "--window", str(wid))
    check("a captured position puts the window back", close(window_frame(wid),
          {"x": origin["x"] + 123, "y": origin["y"] + 77, "w": 640, "h": 420}), json.dumps(window_frame(wid)))

    # Hot keys registered with macOS.
    time.sleep(0.5)  # the app re-registers hot keys after each change to perch.json
    left = next(c for c in perch("shortcuts", "check") if c.get("position") == "left")
    check("the position's shortcut registered with macOS", left["problems"] == [] and left["keys"] == "⌃⌥⌘F18", json.dumps(left))

    # Errors keep their codes.
    code, text = perch("snap", "nope", "--window", str(wid), ok=False)
    check("an unknown position fails with UNKNOWN_POSITION", code != 0 and "UNKNOWN_POSITION" in text, text)

    # The file: written by the app only, private, and valid.
    cfg = home / "perch.json"
    mode = cfg.stat().st_mode & 0o777
    check("perch.json is readable only by you", mode == 0o600, oct(mode))
    data = json.loads(cfg.read_text())
    check("perch.json holds both positions and the display",
          {s["id"] for s in data["positions"]} == {"left", "captured"} and "e2e" in data["displays"])
    checked = perch("config", "check")
    check("config check finds no problems", checked["ok"] and checked["problems"] == [], json.dumps(checked))

    # An edit to the file shows up in the app without a restart.
    data["positions"] = [s for s in data["positions"] if s["id"] != "captured"]
    tmp = cfg.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2))
    os.chmod(tmp, 0o600)
    tmp.replace(cfg)
    time.sleep(1)
    check("an edit to perch.json reaches the app", [s["id"] for s in perch("positions", "list")] == ["left"])

    # Preview draws and goes away by itself; it must not move the window.
    before = window_frame(wid)
    perch("preview", "left", "--display", "e2e")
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
    positions_before = [s["id"] for s in perch("positions", "list")]
    dry = perch("import", "btt", str(preset_file), "--dry-run")
    check("BTT import dry run finds 3 positions and the next-display shortcut, writing nothing",
          len(dry["imported"]) == 3 and dry["skipped"] == [] and [a["action"] for a in dry["shortcuts"]] == ["next-display"]
          and [s["id"] for s in perch("positions", "list")] == positions_before
          and all(a.get("shortcut") is None for a in perch("shortcuts", "list")),
          json.dumps(dry))
    done = perch("import", "btt", str(preset_file))
    ids = {i["position"]["id"]: i["position"] for i in done["imported"]}
    check("BTT import adds the positions with their shortcuts",
          ids.get("btt-exact", {}).get("shortcut") == "ctrl+opt+cmd+f17" and set(ids) == {"btt-exact", "btt-left", "btt-thirds"},
          json.dumps(done))
    next_display = next(a for a in perch("shortcuts", "list") if a["action"] == "next-display")
    check("BTT's Move Window to Next Monitor becomes the next-display shortcut",
          next_display.get("shortcut") == "ctrl+opt+cmd+f13", json.dumps(next_display))
    perch("snap", "btt-exact", "--window", str(wid))
    check("an imported exact frame lands where BTT put it", close(window_frame(wid), exact), json.dumps(window_frame(wid)))
    perch("snap", "btt-left", "--window", str(wid))
    half = {"x": vis["x"], "y": vis["y"], "w": round(vis["w"] / 2), "h": vis["h"]}
    check("an imported left half fills the visible area's left half", close(window_frame(wid), half), json.dumps(window_frame(wid)))
    perch("snap", "btt-thirds", "--window", str(wid))
    third = {"x": vis["x"] + round(vis["w"] / 3), "y": vis["y"], "w": round(vis["w"] / 3), "h": vis["h"]}
    check("an imported grid cycle starts on its first cell", close(window_frame(wid), third), json.dumps(window_frame(wid)))
    perch("snap", "btt-thirds", "--window", str(wid))
    two = {"x": vis["x"], "y": vis["y"], "w": round(vis["w"] * 2 / 3), "h": vis["h"]}
    check("and cycles to its next cell", close(window_frame(wid), two), json.dumps(window_frame(wid)))
    time.sleep(0.5)
    imported_keys = [c for c in perch("shortcuts", "check") if (c.get("position") or "").startswith("btt-")]
    check("imported shortcuts register with macOS", len(imported_keys) == 3 and all(c["problems"] == [] for c in imported_keys),
          json.dumps(imported_keys))

    # Ready-made positions: percent frames for every display, press again for the next place.
    added = perch("positions", "presets", "add", "halves,maximize")
    check("ready-made halves and maximize are added", {p["id"] for p in added["added"]} >=
          {"left-half", "right-half", "maximize", "center"}, json.dumps(added))
    perch("snap", "maximize", "--window", str(wid))  # start from a place that isn't one of left half's
    perch("snap", "left-half", "--window", str(wid))
    check("left half fills the visible area's left half", close(window_frame(wid), half), json.dumps(window_frame(wid)))
    perch("snap", "left-half", "--window", str(wid))
    check("pressing left half again gives two thirds", close(window_frame(wid), two), json.dumps(window_frame(wid)))
    perch("snap", "maximize", "--window", str(wid))
    check("maximize fills the visible area", close(window_frame(wid), vis), json.dumps(window_frame(wid)))
    time.sleep(0.5)
    ready_keys = [c for c in perch("shortcuts", "check") if c.get("position") in ("left-half", "maximize")]
    check("ready-made shortcuts register with macOS", len(ready_keys) == 2 and all(c["problems"] == [] for c in ready_keys),
          json.dumps(ready_keys))

    # Layouts: only the test window, so no real app on this Mac moves.
    perch("move", "--window", str(wid), "--x", "200", "--y", "90", "--w", "700", "--h", "480", "--display", "e2e")
    placed = window_frame(wid)
    saved = perch("layouts", "save", "E2E Desk", "--apps", "perch-e2e-window", "--shortcut", "ctrl+opt+cmd+f16")
    lw = saved["layout"]["windows"]
    check("a layout saves only the apps asked for", saved["created"] and len(lw) == 1 and lw[0]["display"] == "e2e", json.dumps(saved))
    check("the layout knows which Desktop the window is on", isinstance(lw[0].get("desktop"), int) and lw[0]["desktop"] >= 1,
          json.dumps(lw[0]))
    perch("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "500", "--h", "400", "--display", "e2e")
    moved_away = window_frame(wid)
    dry = perch("layouts", "apply", "e2e-desk", "--dry-run")
    check("layout dry run says where, without moving", len(dry["moved"]) == 1 and close(dry["moved"][0]["requested"], placed)
          and close(window_frame(wid), moved_away), json.dumps(dry))
    applied = perch("layouts", "apply", "e2e-desk")
    check("applying the layout puts the window back", close(window_frame(wid), placed) and applied["missing"] == [],
          json.dumps(applied))
    # Updating a layout: a dry run says what changes and saves nothing, --new
    # refuses a name that's taken, --update replaces the windows.
    perch("move", "--window", str(wid), "--x", "300", "--y", "150", "--w", "640", "--h", "420", "--display", "e2e")
    third = window_frame(wid)
    preview = perch("layouts", "save", "e2e-desk", "--update", "--dry-run", "--apps", "perch-e2e-window")
    moved = (preview.get("changes") or {}).get("moved", [])
    check("an update's dry run says the window moved", preview["dryRun"] and len(moved) == 1 and not preview["created"],
          json.dumps(preview))
    still = perch("layouts", "apply", "e2e-desk", "--dry-run")
    check("a dry run saves nothing", close(still["moved"][0]["requested"], placed), json.dumps(still))
    code, text = perch("layouts", "save", "E2E Desk", "--new", "--apps", "perch-e2e-window", ok=False)
    check("--new refuses a layout that exists", code != 0 and "LAYOUT_EXISTS" in text, text)
    updated = perch("layouts", "save", "e2e-desk", "--update", "--apps", "perch-e2e-window")
    after = perch("layouts", "apply", "e2e-desk", "--dry-run")
    check("--update saves where the window is now", not updated["created"] and close(after["moved"][0]["requested"], third)
          and updated["layout"]["shortcut"] == "ctrl+opt+cmd+f16", json.dumps(updated))
    time.sleep(0.5)
    layout_keys = [c for c in perch("shortcuts", "check") if c.get("layout") == "e2e-desk"]
    check("the layout's shortcut registers with macOS", len(layout_keys) == 1 and layout_keys[0]["problems"] == [],
          json.dumps(layout_keys))
    code, text = perch("positions", "shortcut", "set", "left", "ctrl+opt+cmd+f16", ok=False)
    check("a position can't take a layout's shortcut", code != 0 and "SHORTCUT_TAKEN" in text, text)
    perch("layouts", "remove", "e2e-desk")
    check("a removed layout is gone", perch("layouts", "list") == [])

    # Next / previous display: the window keeps its place and share of the screen.
    perch("shortcuts", "set", "next-display", "ctrl+opt+cmd+f15")
    perch("shortcuts", "set", "previous-display", "ctrl+opt+cmd+f14")
    perch("shortcuts", "set", "save-layout", "ctrl+opt+cmd+f13")
    time.sleep(0.5)
    action_keys = [c for c in perch("shortcuts", "check") if c.get("action")]
    check("next display, previous display and save layout shortcuts register with macOS",
          len(action_keys) == 3 and all(c["problems"] == [] for c in action_keys), json.dumps(action_keys))
    code, text = perch("positions", "shortcut", "set", "left", "ctrl+opt+cmd+f15", ok=False)
    check("a position can't take an action's shortcut", code != 0 and "SHORTCUT_TAKEN" in text, text)
    screens = sorted((d for d in perch("displays", "list") if d.get("connected")),
                     key=lambda d: (d["frame"]["x"], d["frame"]["y"]))
    if len(screens) < 2:
        code, text = perch("move", "--window", str(wid), "--display", "next", ok=False)
        check("with one display, next display says so", code != 0 and "ONE_DISPLAY" in text, text)
    else:
        here = next(i for i, d in enumerate(screens) if d["id"] == main["id"])
        there = screens[(here + 1) % len(screens)]
        src, dst = main["visibleFrame"], there["visibleFrame"]
        perch("move", "--window", str(wid), "--x", "0", "--y", "0", "--w", "50", "--h", "100",
              "--unit", "percent", "--area", "visible", "--display", "e2e")
        start = window_frame(wid)
        moved = perch("move", "--window", str(wid), "--display", "next")
        sx, sy = dst["w"] / src["w"], dst["h"] / src["h"]
        want = {"x": round(dst["x"] + (start["x"] - src["x"]) * sx), "y": round(dst["y"] + (start["y"] - src["y"]) * sy),
                "w": round(start["w"] * sx), "h": round(start["h"] * sy)}
        check("next display keeps a left half a left half", close(window_frame(wid), want, tol=3) and moved["toDisplay"] == there["id"],
              json.dumps([window_frame(wid), want]))
        perch("move", "--window", str(wid), "--display", "previous")
        check("previous display brings it back", close(window_frame(wid), start, tol=3), json.dumps([window_frame(wid), start]))
    perch("shortcuts", "clear", "next-display")
    perch("shortcuts", "clear", "previous-display")
    perch("shortcuts", "clear", "save-layout")
    check("cleared action shortcuts are gone", all(a.get("shortcut") is None for a in perch("shortcuts", "list")))

    # Drag to snap: real mouse drags of the test window's title bar.
    def drag_title_to(x, y, shift=False):
        f = window_frame(wid)
        args = [str(DRAG_BIN), str(f["x"] + f["w"] / 2), str(f["y"] + 12), str(x), str(y)] + (["--shift"] if shift else [])
        subprocess.run(args, check=True)
        time.sleep(0.8)

    def park():
        perch("move", "--window", str(wid), "--x", "300", "--y", "200", "--w", "600", "--h", "400", "--display", "e2e", "--area", "visible")

    zs = perch("zones", "status")
    check("drag to snap is on by default, Shift shows zones", zs["enabled"] is True and zs["reveal"] == "shift", json.dumps(zs))
    tiling = zs.get("macOSTiling") or {}
    print(f"  (macOS's own tiling here: {json.dumps(tiling)})")
    full, vis = main["frame"], main["visibleFrame"]
    # macOS never tiles at the bottom edge, so it tests Perch's edges whatever
    # Desktop & Dock says.
    perch("zones", "edge", "set", "bottom", "bottom-half")
    bottom = {"x": vis["x"], "y": vis["y"] + round(vis["h"] / 2), "w": vis["w"], "h": vis["h"] - round(vis["h"] / 2)}
    hit = perch("zones", "hit", "--x", str(full["x"] + full["w"] / 2), "--y", str(full["y"] + full["h"] - 1))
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
    perch("zones", "edge", "set", "bottom", "off")
    park()
    drag_title_to(full["x"] + full["w"] / 2, full["y"] + full["h"] - 1)
    dropped = window_frame(wid)
    check("with the edge off, the window stays where it was let go", not close(dropped, bottom, tol=3), json.dumps(dropped))

    perch("positions", "add", "--name", "E2E Zone", "--id", "e2e-zone")
    zone = {"x": vis["x"] + 100, "y": vis["y"] + 120, "w": 700, "h": 450}
    perch("positions", "frame", "set", "e2e-zone", "--display", "e2e", "--x", "100", "--y", "120", "--w", "700", "--h", "450", "--area", "visible")
    perch("zones", "add", "e2e-zone")
    inside = (zone["x"] + zone["w"] / 2 + 40, zone["y"] + zone["h"] / 2 + 30)
    park()
    drag_title_to(*inside)
    check("without Shift a drop zone doesn't take the window", not close(window_frame(wid), zone, tol=3), json.dumps(window_frame(wid)))
    park()
    drag_title_to(*inside, shift=True)
    check("with Shift held, a window dropped on a zone fills it", close(window_frame(wid), zone, tol=3),
          json.dumps([window_frame(wid), zone]))
    perch("zones", "set", "--enabled", "off")
    park()
    drag_title_to(*inside, shift=True)
    check("with drag to snap off, nothing snaps", not close(window_frame(wid), zone, tol=3), json.dumps(window_frame(wid)))
    perch("zones", "set", "--enabled", "on")
    perch("zones", "remove", "e2e-zone")
    perch("positions", "remove", "e2e-zone")

    # The tour: what this Mac has seen lives in PERCH_HOME, written only by the app.
    t = perch("tour", "status")
    check("a new Mac starts before the first run", t["welcomed"] is False and t["showsNext"] == "welcome", json.dumps(t)[:200])
    perch("tour", "done")
    t = perch("tour", "status")
    check("tour done finishes the first run and leaves nothing new", t["welcomed"] is True and t["new"] == [], json.dumps(t)[:200])
    tour_file = Path(perch("config", "path")["local"]) / "tour.json"
    check("the tour file is readable only by you", tour_file.exists() and tour_file.stat().st_mode & 0o777 == 0o600, str(tour_file))
    perch("tour", "reset", "--step", "auto-update")
    t = perch("tour", "status")
    check("resetting a step brings it back as new", t["new"] == ["auto-update"] and t["showsNext"] == "new", json.dumps(t["new"]))
    shown = perch("tour", "new")
    check("tour new opens What's New", shown["shown"] is True, json.dumps(shown))
    code, text = perch("tour", "done", "--step", "no-such-step", ok=False)
    check("an unknown step is refused with BAD_INPUT", code != 0 and "BAD_INPUT" in text, text)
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
