"""Project policy for in-game text used by both edit and commit checks."""

import re
from pathlib import Path

WORLD_TEXT = re.compile(r"\b(Label3D|TextMesh)\b")
GAME_SUFFIXES = {".gd", ".tscn", ".tres", ".scn"}
EXCLUDED = {"tests", "art_source", "docs", "scripts"}


def game_file(name):
    path = Path(name)
    return (path.suffix.lower() in GAME_SUFFIXES and bool(path.parts)
            and path.parts[0].lower() not in EXCLUDED and not path.parts[0].startswith("."))
