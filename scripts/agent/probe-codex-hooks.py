"""Prepare an isolated Codex hook probe. Never change project or user trust."""

import argparse
import json
import secrets
import shutil
import sys
import tempfile
from pathlib import Path


def prepare(parent):
    folder = Path(tempfile.mkdtemp(prefix="codex-hook-probe-", dir=parent))
    settings = folder / ".codex"
    settings.mkdir()
    shutil.copyfile(__file__, folder / "probe.py")
    # Let an explicitly authorized read delegation use this directory as its root.
    scripts = ".claude/skills/codex/scripts"
    (folder / scripts).mkdir(parents=True)
    for name in ("codex-task.py", "codex_cli.py"):
        shutil.copyfile(Path(__file__).resolve().parents[2] / scripts / name, folder / scripts / name)
    command = "uv run --no-python-downloads probe.py --event"
    hooks = {}
    for event in ("SessionStart", "PostCompact", "PreToolUse"):
        group = {"hooks": [{"type": "command", "command": command, "timeout": 10}]}
        if event == "PreToolUse":
            group["matcher"] = "^(Bash|apply_patch)$"
        hooks[event] = [group]
    (settings / "hooks.json").write_text(json.dumps({"hooks": hooks}, indent=2) + "\n", encoding="utf-8")
    return folder


def handle(payload, directory):
    event = payload["hook_event_name"]
    if event == "SessionStart":
        result = f"SessionStart {secrets.token_hex(6)}"
        print("ApocalypseRV probe token:", result)
    elif event == "PostCompact":
        result = "PostCompact"
    elif event == "PreToolUse":
        tool = payload.get("tool_name")
        if tool not in ("Bash", "apply_patch"):
            return
        deny = "APRV_DENY_PROBE" in (payload.get("tool_input") or {}).get("command", "")
        result = f"{tool} " + ("deny" if deny else "allow")
        if deny:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": event, "permissionDecision": "deny",
                              "permissionDecisionReason": "ApocalypseRV probe blocked the test marker."}}))
    else:
        return
    # Never persist tool arguments, prompts or session identifiers.
    with (directory / "events.txt").open("a", encoding="utf-8") as stream:
        stream.write(result + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--event", action="store_true", help=argparse.SUPPRESS)
    if parser.parse_args().event:
        handle(json.load(sys.stdin), Path(__file__).resolve().parent)
    else:
        scratch = Path(__file__).resolve().parents[2] / ".godot"
        scratch.mkdir(exist_ok=True)
        print(prepare(scratch))
        print("Review the generated .codex/hooks.json and probe.py before testing. No trust changes made.")
