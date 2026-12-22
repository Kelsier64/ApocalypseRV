"""Print live project and machine context for the SessionStart hooks."""

import json
import os
import platform
import re
import socket
import subprocess
import sys
from datetime import datetime

from tooling import ROOT, find_tool, git, godot_console, read_json, utf8_console


def constant(path, pattern):
    if not path.is_file():
        return "?"
    match = re.search(pattern, path.read_text(encoding="utf-8"), re.MULTILINE)
    return match[1] if match else "?"


def summarize_tests(root, head):
    directory = root / ".godot/test-logs"
    reports = sorted(directory.glob("*-all-*/results.json"), reverse=True)
    if not reports:
        return "none recorded in .godot/test-logs"
    path = reports[0]
    try:
        report = read_json(path)
        results = report["results"]
        ran = [row for row in results if row["name"] != "import"]
        failed = [f"{row['name']} ({row['status']})" for row in ran if row["status"] != "PASS"]
        selected = [row["name"] for row in report["selected"]]
        missing = [name for name in selected if name not in {row["name"] for row in results}]
        commit = report["metadata"]["commit"]
        stamp = path.parent.name[:15]
        state = f"commit {commit[:8]}"
        if commit[:8] == head:
            state = "this HEAD, dirty tree" if report["metadata"]["working_tree"] else "this HEAD, clean tree"
        text = f"({stamp}, {state}): {sum(row['status'] == 'PASS' for row in ran)}/{len(selected)} passed"
        if failed:
            text += f"; failed: {', '.join(failed)}"
        if missing:
            reason = "stopped early" if failed else "INCOMPLETE, interrupted or still running"
            text += f"; {reason}: {len(missing)} not run"
        days = (datetime.now() - datetime.strptime(stamp, "%Y%m%d-%H%M%S")).days
        behind = 0
        if commit and commit[:8] != head:
            count = git(root, "rev-list", "--count", f"{commit}..HEAD", check=False).stdout.strip()
            behind = int(count) if count.isdecimal() else 0
        if behind > 20 or days > 3:
            text += f" -- STALE ({behind} commits and {days} days behind HEAD; rerun uv run scripts/test.py)"
        return text
    except (ValueError, KeyError, OSError, TypeError):
        return f"unreadable report in {path.parent.name}; rerun uv run scripts/test.py"


def summarize_ci(root):
    try:
        result = subprocess.run(["gh", "run", "list", "--workflow", "tests.yml", "--branch", "main", "--limit", "1",
                                 "--json", "conclusion,status,headSha,createdAt"],
                                cwd=root, capture_output=True, encoding="utf-8", timeout=10, check=False)
        run = json.loads(result.stdout)[0]
        return f"{run['conclusion'] or run['status']} at {run['headSha'][:8]} ({run['createdAt'][:16]}Z)"
    except (OSError, subprocess.SubprocessError, ValueError, IndexError, KeyError, TypeError):
        return "unavailable (gh missing, offline, or not logged in)"


def comfy_status():
    url = "http://127.0.0.1:8188"
    try:
        with socket.create_connection(("127.0.0.1", 8188), timeout=0.2):
            return url
    except OSError:
        return f"unavailable at {url}"


def machine(root):
    tools = []
    for name in ("godot", "blender", "codex", "agy", "ffmpeg"):
        path = find_tool(name, root=root)
        if path is None:
            tools.append(f"{name} missing")
        elif name == "godot":
            try:
                version = subprocess.check_output([godot_console(path), "--version"], encoding="utf-8",
                                                  stderr=subprocess.DEVNULL, timeout=3).strip()
            except (OSError, subprocess.SubprocessError):
                version = "version unavailable"
            tools.append(f"Godot {version} ({path})")
        else:
            tools.append(f"{name} {path}")
    if os.name == "nt":
        tools.append(f"ComfyUI {comfy_status()}")
    return f"{platform.system()} {platform.release()}; " + "; ".join(tools)


def main():
    utf8_console()
    try:
        branch = git(ROOT, "branch", "--show-current").stdout.strip() or "(detached)"
        head = git(ROOT, "rev-parse", "--short=8", "HEAD").stdout.strip()
        dirty = len(git(ROOT, "status", "--porcelain").stdout.splitlines())
        counts = git(ROOT, "rev-list", "--left-right", "--count", "origin/main...HEAD", check=False).stdout.split()
        relation = f"{counts[1]} ahead, {counts[0]} behind origin/main (as of last fetch)" if len(counts) == 2 else "no origin/main"
        generation = constant(ROOT / "world/terrain/world_profile.gd", r"CURRENT_GENERATION\s*:=\s*(\d+)")
        pattern = r"^const VERSION\s*:?=\s*(\d+)"
        checkpoint = constant(ROOT / "rv/checkpoint.gd", pattern)
        snapshot = constant(ROOT / "rv/vehicle_snapshot.gd", pattern)
        pinned = (ROOT / ".godot-version").read_text(encoding="utf-8").strip()
        tests = sum(path.is_file() for path in (ROOT / "tests").glob("test_*.gd"))
        print("ApocalypseRV live context (read from the repository; prefer it over prose in docs)")
        print(f"- Git: branch {branch} at {head}; {relation}; {dirty} uncommitted paths")
        print(f"- Versions in code: world generation v{generation}, Checkpoint v{checkpoint}, VehicleSnapshot v{snapshot}; Godot {pinned} pinned")
        print(f"- Automated checks: {tests} top-level tests/test_*.gd plus main-scene smoke")
        print(f"- CI Godot tests on main: {summarize_ci(ROOT)}")
        print(f"- Last full local test run: {summarize_tests(ROOT, head)}")
        print(f"- Machine: {machine(ROOT)}")
    except Exception as error:
        print(f"session-context: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
