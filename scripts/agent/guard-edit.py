"""Block world-space text that a Claude Code edit adds to game files."""

import argparse
import json
import sys
from pathlib import Path

from edit_policy import WORLD_TEXT, game_file
from tooling import ROOT, utf8_console

def game_path(path, cwd):
    candidate = (cwd / path).resolve()
    if not candidate.is_relative_to(ROOT):
        return None
    relative = candidate.relative_to(ROOT)
    parts = relative.parts
    if len(parts) > 3 and parts[:2] in {
        (".claude", "worktrees"), (".godot", "agent-work"), (".godot", "codex-worktrees"),
    }:
        relative = Path(*parts[3:])
    return relative.as_posix() if game_file(relative) else None


def blocked_edit(payload):
    tool = payload.get("tool_input") or {}
    cwd = Path(payload.get("cwd") or Path.cwd())
    relative = game_path(tool.get("file_path") or "", cwd)
    if relative:
        additions = [tool.get("content"), tool.get("new_string")]
        additions.extend(edit.get("new_string") for edit in tool.get("edits", []))
        if any(WORLD_TEXT.search(text) for text in additions if text):
            return relative
    return None


def main():
    utf8_console()
    argparse.ArgumentParser(description=__doc__).parse_args()
    try:
        relative = blocked_edit(json.loads(sys.stdin.buffer.read().decode("utf-8-sig")))
        if not relative:
            return 0
        print(f"Blocked: this edit adds Label3D/TextMesh to {relative}. Use screen-space UI for prompts "
              "and status, and a texture, decal, or device screen for essential in-fiction text.", file=sys.stderr)
    except Exception as error:
        print(f"guard-edit: {error}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
