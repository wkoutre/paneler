#!/usr/bin/env python3
"""Generates Sources/Paneler/DesignTokens.swift, and the token block at the top
of DESIGN.md, from Design/tokens.json.

Design/tokens.json is Paneler's design system, the same file as the "Paneler
design system" artifact's project/tokens.json. Edit the tokens there, then
run `make tokens`. `make test` runs this with --check: it fails when either is
out of date, or when a pair of colours the design system promises to
be readable (CONTRAST below) falls under its WCAG ratio in either theme.
"""
import json, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "Design/tokens.json"
OUT = ROOT / "Sources/Paneler/DesignTokens.swift"
DOC = ROOT / "DESIGN.md"

# (foreground, background, minimum ratio): every pairing the usage notes
# promise. 4.5 for text, 3 for glyphs, control edges and large text.
CONTRAST = [
    *[(fg, bg, 4.5) for fg in ("text", "text-secondary", "text-tertiary") for bg in ("canvas", "sidebar", "panel", "raised", "hover", "selected")],
    ("accent-text", "panel", 4.5), ("accent-text", "canvas", 4.5), ("accent-text", "accent-tint", 4.5),
    ("on-accent", "accent", 4.5), ("on-accent", "accent-hover", 4.5),
    ("success", "success-tint", 4.5), ("success", "panel", 4.5),
    ("warning", "warning-tint", 4.5), ("warning", "panel", 4.5),
    ("danger", "danger-tint", 4.5), ("danger", "panel", 4.5), ("danger", "canvas", 4.5),
    ("text", "warning-tint", 4.5), ("text", "danger-tint", 4.5), ("text", "accent-tint", 4.5), ("text", "display", 4.5),
    ("border-strong", "panel", 3), ("border-strong", "canvas", 3),
    ("accent", "display", 3), ("accent", "panel", 3), ("focus-ring", "panel", 3), ("focus-ring", "canvas", 3),
    *[("#ffffff", tile, 4.5) for tile in ("tile-sky", "tile-teal", "tile-violet", "tile-rose", "tile-neutral")],
]

# The text size a person chooses (General › Text size) scales the text styles
# and the families here: sizes hold text (a row, a button, an icon tile), so
# they grow with it. Spacing and radii don't. Those tokens are read through
# DS.text and DS.scaled (Sources/Paneler/TextScale.swift) each time they are
# used, so the values in Design/tokens.json are the ones at the default size.
SCALED = {"size"}

def ident(name):
    parts = re.split(r"[-_.]", name)
    s = parts[0] + "".join(p[:1].upper() + p[1:] for p in parts[1:])
    return s if not s[0].isdigit() else "_" + s

def hexval(v):
    v = v.lstrip("#")
    if len(v) == 3: v = "".join(c * 2 for c in v)
    return "0x" + v[:6].upper()

def px(v):
    return float(str(v).replace("px", ""))

def themed(tok):
    v = tok["value"]
    return (v["light"], v.get("dark", v["light"])) if isinstance(v, dict) else (v, v)

def luminance(h):
    h = h.lstrip("#")
    def f(c):
        c = int(c, 16) / 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = f(h[0:2]), f(h[2:4]), f(h[4:6])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def ratio(a, b):
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)

def contrast_problems(t):
    colors = {tok["name"]: themed(tok) for tok in t["color"]["tokens"]}
    def get(name, i):
        return name if name.startswith("#") else colors[name][i]
    problems = []
    for fg, bg, need in CONTRAST:
        for i, theme in enumerate(("light", "dark")):
            r = ratio(get(fg, i), get(bg, i))
            if r < need:
                problems.append(f"{fg} on {bg} ({theme}) is {r:.2f}:1, needs {need}:1")
    return problems

def shadow_layers(css):
    layers = []
    for part in re.split(r",(?![^(]*\))", css):
        m = re.match(r"\s*(-?[\d.]+)(?:px)?\s+(-?[\d.]+)(?:px)?\s+([\d.]+)(?:px)?\s+rgba\(([^)]*)\)", part)
        if not m:
            sys.exit(f"gen-tokens: can't read shadow layer {part!r}")
        r, g, b, a = [float(x) for x in m.group(4).split(",")]
        layers.append((float(m.group(1)), float(m.group(2)), float(m.group(3)), r / 255, g / 255, b / 255, a))
    return layers

def generate(t):
    themes = [th["id"] for th in t["color"]["themes"]]
    assert themes[:2] == ["light", "dark"], "expected light then dark themes"
    out = ["// Generated from Design/tokens.json by scripts/gen-tokens.py. Do not edit.",
           "// Change the tokens there and run `make tokens`.", "",
           "import AppKit", "import SwiftUI", "",
           "/// Paneler's design tokens. See Design/tokens.json for what each is for.",
           "/// Text styles and sizes are at the chosen text size (TextScale.swift); the",
           "/// numbers here are theirs at the default one.",
           "enum DS {"]
    out.append("    enum Palette {")
    for tok in t["color"]["tokens"]:
        l, d = themed(tok)
        out.append(f"        /// {tok['usage']}")
        out.append(f"        static let {ident(tok['name'])} = dynamic(light: {hexval(l)}, dark: {hexval(d)})")
    out.append("    }")
    for fam, enum in (("spacing", "Space"), ("radius", "Radius"), ("size", "Size")):
        out.append(f"    enum {enum} {{")
        for tok in t.get(fam, {"tokens": []})["tokens"]:
            out.append(f"        /// {tok['usage']}")
            if fam in SCALED:
                out.append(f"        static var {ident(tok['name'])}: CGFloat {{ DS.scaled({px(tok['value']):g}) }}")
            else:
                out.append(f"        static let {ident(tok['name'])}: CGFloat = {px(tok['value']):g}")
        out.append("    }")
    out.append("    enum TextStyle {")
    for g in t["type"]["groups"]:
        design = ".monospaced" if g["family"] == "mono" else ".default"
        for s in g["styles"]:
            w = {400: ".regular", 500: ".medium", 600: ".semibold", 700: ".bold"}[int(s["fontWeight"])]
            out.append(f"        /// {s.get('usage', '')}")
            out.append(f"        static var {ident(s['name'])}: Font {{ Font.system(size: DS.text({px(s['fontSize']):g}), weight: {w}, design: {design}) }}")
            if "letterSpacing" in s:
                out.append(f"        static let {ident(s['name'])}Tracking: CGFloat = {px(s['letterSpacing']):g}")
    out.append("    }")
    out.append("    enum Shadow {")
    for tok in t.get("shadow", {}).get("tokens", []):
        l, d = themed(tok)
        def arr(layers):
            return "[" + ", ".join(f"Layer(x: {x:g}, y: {y:g}, blur: {b:g}, red: {r:.4f}, green: {g_:.4f}, blue: {bl:.4f}, alpha: {a:g})"
                                   for x, y, b, r, g_, bl, a in layers) + "]"
        out.append(f"        /// {tok['usage']}")
        out.append(f"        static let {ident(tok['name'])} = (light: {arr(shadow_layers(l))}, dark: {arr(shadow_layers(d))})")
    out.append("        struct Layer { let x, y, blur, red, green, blue, alpha: CGFloat }")
    out.append("    }")
    out.append("}")
    out.append("")
    out.append("private func dynamic(light: UInt32, dark: UInt32) -> Color {")
    out.append("    func ns(_ v: UInt32) -> NSColor {")
    out.append("        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)")
    out.append("    }")
    out.append("    return Color(nsColor: NSColor(name: nil) { appearance in")
    out.append("        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light)")
    out.append("    })")
    out.append("}")
    return "\n".join(out) + "\n"

tokens = json.loads(SRC.read_text())
problems = contrast_problems(tokens)
if problems:
    sys.exit("gen-tokens: colours below their contrast promise:\n  " + "\n  ".join(problems))
def front_matter(t):
    """The token block at the top of DESIGN.md (https://github.com/google-labs-code/design.md).
    Token names stay as they are in Design/tokens.json, so `space-4` there is
    `space-4` here and DS.Space.space4 in Swift."""
    q = lambda v: json.dumps(v, ensure_ascii=False)
    def themed_value(tok, theme):
        v = tok["value"]
        return v.get(theme, v["light"]) if isinstance(v, dict) else v
    out = ["# Generated from Design/tokens.json by scripts/gen-tokens.py. Do not edit",
           "# this block: change the tokens there and run `make tokens`.",
           "version: alpha", f"name: {q(t['name'])}", "colors:",
           "  # The format's name for the accent. In code it is always `accent`.",
           '  primary: "{colors.light.accent}"']
    for theme in ("light", "dark"):
        out.append(f"  {theme}:")
        for tok in t["color"]["tokens"]:
            note = f" # {tok['usage']}" if theme == "light" else ""
            out.append(f"    {tok['name']}: {q(themed_value(tok, theme))}{note}")
    out.append("typography:")
    for g in t["type"]["groups"]:
        for s in g["styles"]:
            out.append(f"  {s['name']}: # {s.get('usage', '')}")
            out.append(f"    fontFamily: {q(t['type']['families'][g['family']])}")
            for key in ("fontSize", "fontWeight", "lineHeight", "letterSpacing"):
                if key in s: out.append(f"    {key}: {q(s[key])}")
    # The format has no family for control sizes, so they sit with spacing.
    for key, families in (("rounded", ("radius",)), ("spacing", ("spacing", "size"))):
        out.append(f"{key}:")
        for tok in (tok for fam in families for tok in t.get(fam, {"tokens": []})["tokens"]):
            out.append(f"  {tok['name']}: {q(tok['value'])} # {tok['usage']}")
    out.append("shadow:")
    for theme in ("light", "dark"):
        out.append(f"  {theme}:")
        for tok in t.get("shadow", {"tokens": []})["tokens"]:
            note = f" # {tok['usage']}" if theme == "light" else ""
            out.append(f"    {tok['name']}: {q(themed_value(tok, theme))}{note}")
    return "\n".join(out) + "\n"

def with_front_matter(doc, block):
    """`doc` with its front matter replaced. The prose below it is written by hand."""
    m = re.match(r"---\n.*?^---\n", doc, re.S | re.M)
    if not m:
        sys.exit("gen-tokens: DESIGN.md must start with its token block, between two --- lines")
    return f"---\n{block}---\n" + doc[m.end():]

doc = DOC.read_text()
files = {OUT: generate(tokens), DOC: with_front_matter(doc, front_matter(tokens))}
if "--check" in sys.argv:
    for path, text in files.items():
        if not path.exists() or path.read_text() != text:
            sys.exit(f"gen-tokens: {path.relative_to(ROOT)} is out of date; run `make tokens`")
    print("gen-tokens: DesignTokens.swift and DESIGN.md are current and every contrast pair holds")
else:
    for path, text in files.items():
        path.write_text(text)
        print(f"wrote {path.relative_to(ROOT)}")
