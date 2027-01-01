"""ApocalypseRV settings for the codex skill's runner (.claude/skills/codex/scripts/codex-task.py)."""

import os
import shlex
import sys
from pathlib import Path

WRITE_RULES = """- Record problems you leave behind in ISSUES.md.
- Test with uv run scripts/test.py --test-filter for the tests that cover the change. Run the full suite at most once, as the last check before committing, and only when the change touches shared code (core/, save or checkpoint code, world generation) or the caller coverage rule below or the brief requires it. When a full run fails, rerun only the failing tests while you fix them.
- Follow the caller coverage rule in .codex/skills/apocalypse-rv-tests/SKILL.md when changing or removing an interface, including playground callers.
- The first Godot run in a new worktree imports from scratch."""

IMAGE_RULES = """- Images for the game contain no readable text, labels, hints, item names or status, unless the brief asks for a physical sign, a maker's plate or an instrument screen."""


def godot_writable_roots():
    if os.name == "nt":
        return [Path(os.environ.get(key) or Path.home() / "AppData" / suffix) / "Godot"
                for key, suffix in (("APPDATA", "Roaming"), ("LOCALAPPDATA", "Local"))]
    if sys.platform == "darwin":
        return [Path.home() / "Library/Application Support/Godot", Path.home() / "Library/Caches/Godot"]
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    return [data / "godot", cache / "godot"]


def settings(root):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts/agent"))
    from tooling import find_tool

    godot = find_tool("godot", root=root)
    godot_rule = (
        f"- Godot: {godot}. Use it for direct runs and pass it to uv run scripts/test.py --godot {shlex.quote(str(godot))}."
        if godot else "- No Godot was found on the host. Report BLOCKED if the task needs Godot."
    )
    return {
        "codex": find_tool("codex", root=root),
        "scratch": ".godot",
        "writable_dirs": godot_writable_roots(),
        "write_rules": f"{WRITE_RULES}\n{godot_rule}",
        "image_rules": IMAGE_RULES,
        "held_changes": "a save format or a version constant (generation_version, VERSION)",
    }
