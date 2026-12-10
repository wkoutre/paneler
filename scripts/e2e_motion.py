"""How a window moved, from scripts/e2e-trace.swift's samples: the checks
scripts/e2e-live.py makes on Paneler's snap animation. Pure, so it is tested
without a Mac (`python3 scripts/e2e_motion.py --self-test`)."""
import sys

KEYS = ("x", "y", "w", "h")
# Changes closer together than this are one frame: Paneler writes a frame's
# position and size one after the other, within a millisecond or two.
SAME_FRAME = 0.004


def frames(samples):
    """The samples grouped into frames: [(time, rect)], each frame's last rect."""
    out = []
    for s in samples:
        rect = {k: s[k] for k in KEYS}
        if out and s["t"] - out[-1][2] <= SAME_FRAME:
            out[-1] = (out[-1][0], rect, s["t"])
        else:
            out.append((s["t"], rect, s["t"]))
    return [(t, r) for t, r, _ in out]


def analyze(samples, start, end):
    """What the glide from `start` to `end` looked like: frame count, rate,
    longest pause, whether every edge moved one way only (no two-step, no
    bounce back), and whether it landed."""
    fs = frames(samples)
    moving = [f for f in fs if any(abs(f[1][k] - start[k]) > 0.5 for k in KEYS)]
    if not moving:
        return {"frames": 0, "fps": 0, "longestGap": 0, "oneWay": True, "landed": False, "seconds": 0}
    times = [t for t, _ in moving]
    span = times[-1] - times[0]
    gaps = [b - a for a, b in zip(times, times[1:])]
    one_way = True
    for k in ("x", "y", "right", "bottom"):
        def edge(r):
            if k == "right": return r["x"] + r["w"]
            if k == "bottom": return r["y"] + r["h"]
            return r[k]
        direction = edge(end) - edge(start)
        values = [edge(start)] + [edge(r) for _, r in moving]
        for a, b in zip(values, values[1:]):
            step = b - a
            # An edge that shouldn't move may wobble by a point; one that moves never goes back.
            if (direction == 0 and abs(b - edge(start)) > 1) or (direction != 0 and step * direction < -1):
                one_way = False
    last = moving[-1][1]
    return {
        "frames": len(moving),
        "fps": (len(moving) - 1) / span if span > 0 else 0,
        "longestGap": max(gaps) if gaps else 0,
        "oneWay": one_way,
        "landed": all(abs(last[k] - end[k]) <= 2 for k in KEYS),
        "seconds": span,
    }


def self_test():
    start = {"x": 0, "y": 0, "w": 400, "h": 300}
    end = {"x": 600, "y": 0, "w": 800, "h": 300}
    smooth = []
    for i in range(1, 19):  # 18 frames over 0.3 s, each written as position then size
        p = i / 18
        t = i / 60
        smooth.append({"t": t, "x": 600 * p, "y": 0, "w": 400 + 400 * (i - 1) / 18, "h": 300})
        smooth.append({"t": t + 0.001, "x": 600 * p, "y": 0, "w": 400 + 400 * p, "h": 300})
    a = analyze(smooth, start, end)
    assert a["frames"] == 18 and abs(a["fps"] - 60) < 0.5 and a["oneWay"] and a["landed"], a
    assert a["longestGap"] < 0.02, a
    # A two-step move: the window first jumps to the new size, then back, then moves.
    two_step = [{"t": 0.01, "x": 0, "y": 0, "w": 800, "h": 300}, {"t": 0.02, "x": 0, "y": 0, "w": 300, "h": 300},
                {"t": 0.03, "x": 600, "y": 0, "w": 800, "h": 300}]
    assert not analyze(two_step, start, end)["oneWay"]
    # A jump: one frame, landed.
    jump = analyze([{"t": 0.01, **end}], start, end)
    assert jump["frames"] == 1 and jump["landed"], jump
    # A stall shows as a long gap.
    stall = smooth[:10] + [dict(s, t=s["t"] + 0.2) for s in smooth[10:]]
    assert analyze(stall, start, end)["longestGap"] > 0.2
    # A still edge that wobbles more than a point is not one way.
    wobble = [dict(s) for s in smooth]
    wobble[5]["y"] = 6
    assert not analyze(wobble, start, end)["oneWay"]
    print("e2e_motion: self-test passed")


if __name__ == "__main__" and "--self-test" in sys.argv:
    self_test()
