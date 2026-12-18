#!/usr/bin/env python3
"""Checks skills/paneler/SKILL.md against the command line.

skills/paneler/SKILL.md is the agent skill people install with
`npx skills add wkoutre/paneler` (or Settings › Agents › Install Skill): it
gets an agent to find or install the `paneler` command, learn it from
`paneler --llms`, and know what it can change. Its "What it can do" table is
the one list of that. `make test` runs this with --check, which fails when:

- a top-level command or group of cli/src/bin.ts is missing from the table, or
  the table names one the command line no longer has;
- the skill tells an agent to run a `paneler` command or option that doesn't
  exist;
- the skill's front matter breaks the Agent Skills format.

So a change that adds or renames a command group can't merge without the skill
saying so. It reads the source as text, so it needs no build.
"""
import pathlib, re, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from cli_commands import cli_commands

ROOT = pathlib.Path(__file__).resolve().parent.parent
SKILL = ROOT / "skills/paneler/SKILL.md"
TABLE_HEADING = "What it can do"
# What incur adds to every command line (`paneler --help` lists them).
BUILTIN_COMMANDS = {"skills add", "skills list", "mcp add", "mcp doctor", "completions"}
GLOBAL_OPTIONS = {"help", "llms", "llms-full", "schema", "json", "format", "version", "full-output",
                  "filter-output", "token-count", "token-limit", "token-offset", "mcp", "depth", "no-global"}


def front_matter(text, problems):
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        problems.append("SKILL.md must start with front matter between --- lines.")
        return {}
    fields = {}
    for line in m.group(1).splitlines():
        key, _, value = line.partition(":")
        fields[key.strip()] = value.strip()
    name, description = fields.get("name", ""), fields.get("description", "")
    if name != SKILL.parent.name:
        problems.append(f"Its name is {name!r}; the Agent Skills format wants the folder's name, {SKILL.parent.name!r}.")
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name) or len(name) > 64:
        problems.append("Its name must be lowercase letters, digits and hyphens, at most 64 characters.")
    if not 1 <= len(description) <= 1024 or re.search(r"[<>]", description):
        problems.append("Its description must be 1 to 1024 characters, with no < or >.")
    return fields


def table(text, problems):
    """The rows of the "What it can do" table: [(["status", "doctor"], "See the setup…")]."""
    m = re.search(rf"^##[^\n]*{re.escape(TABLE_HEADING)}[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    if not m:
        problems.append(f"SKILL.md has no \"{TABLE_HEADING}\" section.")
        return []
    rows = []
    for line in m.group(1).splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 2 or set(cells[0]) <= set("- ") or cells[0] == "Commands": continue
        names = re.findall(r"`([^`]+)`", cells[0])
        if not names:
            problems.append(f"The row {line.strip()!r} names no command in backticks.")
            continue
        rows.append((names, cells[1]))
    return rows


def commands_mentioned(text):
    """Every `paneler …` the skill tells an agent to run, inline or on a line of a code block."""
    out = re.findall(r"`(paneler [^`]+)`", text)
    for block in re.findall(r"^```[^\n]*\n(.*?)^```", text, re.M | re.S):
        out += [line.strip() for line in block.splitlines() if line.strip().startswith("paneler ")]
    return out


def check(text, commands):
    problems = []
    front_matter(text, problems)
    rows = table(text, problems)
    groups = {name.split()[0] for name in commands}
    listed = [n for names, _ in rows for n in names]
    for name in sorted(groups - set(listed)):
        problems.append(f"`paneler {name}` isn't in the \"{TABLE_HEADING}\" table. Add it to a row that fits.")
    for name in sorted(set(listed) - groups):
        problems.append(f"The table names `{name}`, and the command line has no `paneler {name}`.")
    for name in sorted({n for n in listed if listed.count(n) > 1}):
        problems.append(f"The table names `{name}` more than once.")

    known = set(commands) | BUILTIN_COMMANDS
    for line in commands_mentioned(text):
        path, words = [], line.split()[1:]
        for w in words:
            if w.startswith(("-", "<")) or " ".join(path) in known: break
            nxt = " ".join(path + [w])
            if not any(k == nxt or k.startswith(nxt + " ") for k in known):
                problems.append(f"SKILL.md says to run `{line}`, and the command line has no `paneler {nxt}`.")
                path = None
                break
            path.append(w)
        if path is None: continue
        name = " ".join(path)
        if path and name not in known:
            problems.append(f"SKILL.md says to run `{line}`, and `paneler {name}` is a group, not a command.")
            continue
        allowed = GLOBAL_OPTIONS | commands.get(name, set())
        for option in re.findall(r"--([A-Za-z][\w-]*)", line):
            if option not in allowed:
                problems.append(f"SKILL.md says to run `{line}`, and `paneler {name}` has no --{option}.".replace("paneler  ", "paneler "))
    return rows, problems


def self_test():
    commands = {"status": set(), "positions add": {"name"}, "positions list": set(), "snap": {"dry-run"}}
    good = ("---\nname: paneler\ndescription: Use paneler.\n---\n\n## What it can do\n\n"
            "| Commands | What they change |\n| --- | --- |\n| `status` · `positions` | Positions. |\n| `snap` | Snap. |\n\n"
            "Run `paneler positions add --name Code`, `paneler snap <position> --dry-run` and `paneler --llms`.\n")
    rows, problems = check(good, commands)
    assert not problems, problems
    assert rows == [(["status", "positions"], "Positions."), (["snap"], "Snap.")], rows
    cases = {
        "a missing group": (good.replace("| `snap` | Snap. |\n", ""), "`paneler snap` isn't in"),
        "a gone group": (good.replace("`snap` |", "`snap` · `zones` |"), "no `paneler zones`"),
        "a gone command": (good + "Then `paneler positions move 1`.\n", "no `paneler positions move`"),
        "a group run alone": (good + "Then `paneler positions`.\n", "is a group, not a command"),
        "a gone option": (good.replace("--name", "--sort"), "has no --sort"),
        "a code block": (good + "```sh\npaneler positions clear\n```\n", "no `paneler positions clear`"),
        "a wrong name": (good.replace("name: paneler", "name: Paneler"), "folder's name"),
        "a twice-named group": (good.replace("`snap` |", "`snap` · `status` |"), "more than once"),
    }
    for what, (text, expected) in cases.items():
        _, problems = check(text, commands)
        assert any(expected in p for p in problems), f"{what}: expected {expected!r} in {problems}"
    print(f"gen-skill: self-test passed ({len(cases)} cases)")


def main():
    if "--self-test" in sys.argv:
        return self_test()
    _, problems = check(SKILL.read_text(), cli_commands())
    if problems:
        print("gen-skill: skills/paneler/SKILL.md and the command line disagree (AGENTS.md, \"The agent skill\").", file=sys.stderr)
        for p in problems: print(f"  - {p}", file=sys.stderr)
        sys.exit(1)
    print("gen-skill: skills/paneler/SKILL.md matches the command line")


main()
