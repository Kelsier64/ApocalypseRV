"""Paths, executable discovery, and subprocess conventions for repository tools."""

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

if __package__:
    from . import engine
else:
    import engine

ROOT = Path(__file__).resolve().parents[2]
CONFIG = "tools.local.json"


def git(root, *args, check=True):
    return subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, encoding="utf-8",
        errors="replace", check=check,
    )


def git_paths(root, *args):
    return set(git(root, args[0], "-z", *args[1:]).stdout.rstrip("\0").split("\0")) - {""}


def read_json(path):
    # Old Windows runner reports may contain a BOM.
    return json.loads(path.read_text(encoding="utf-8-sig"))


def local_config(root):
    path = root / CONFIG
    return read_json(path) if path.is_file() else {}


def executable(path):
    if not path:
        return None
    location = Path(path).expanduser()
    if location.is_file() and os.access(location, os.X_OK):
        return location.resolve()
    found = shutil.which(str(location))
    return Path(found).resolve() if found else None


def windows_candidates(tool):
    local = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData/Local")
    program_files = Path(os.environ.get("ProgramFiles") or "C:/Program Files")
    if tool == "codex":
        copies = list((local / "OpenAI/Codex/bin").glob("*/codex.exe"))
        copies += [root / "app/resources/codex.exe" for root in packaged_roots("OpenAI.Codex_")]
        return sorted(copies, key=modified_time, reverse=True)
    if tool == "blender":
        # The installer keeps one folder per version, such as "Blender 5.2"; prefer the newest.
        return sorted((program_files / "Blender Foundation").glob("Blender */blender.exe"),
                      key=lambda path: tuple(map(int, re.findall(r"\d+", path.parent.name))), reverse=True)
    paths = {
        "agy": [local / "agy/bin/agy.exe", local / "Programs/Antigravity/bin/agy.exe",
                program_files / "Google/Antigravity/bin/agy.exe"],
        "ffmpeg": [local / "Microsoft/WinGet/Links/ffmpeg.exe", program_files / "ffmpeg/bin/ffmpeg.exe",
                   Path.home() / "scoop/shims/ffmpeg.exe",
                   *sorted((local / "Microsoft/WinGet/Packages").glob("*FFmpeg*/*/bin/ffmpeg.exe"),
                           key=modified_time, reverse=True)],
    }
    return paths[tool]


def packaged_roots(prefix):
    # WindowsApps denies directory listing, so a glob there finds nothing; the
    # per-user package repository names each installed package's folder.
    import winreg
    key_path = r"Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages"
    roots = []
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key_path) as packages:
            for index in range(winreg.QueryInfoKey(packages)[0]):
                name = winreg.EnumKey(packages, index)
                if name.startswith(prefix):
                    with winreg.OpenKey(packages, name) as package:
                        roots.append(Path(winreg.QueryValueEx(package, "PackageRootFolder")[0]))
    except OSError:
        pass
    return roots


def modified_time(path):
    try:
        return path.stat().st_mtime
    except OSError:
        return 0


def mac_candidates(tool):
    bundles = {
        "codex": ["Codex.app/Contents/Resources/codex"],
        "agy": ["Antigravity.app/Contents/Resources/app/bin/agy",
                "Antigravity.app/Contents/MacOS/agy"],
        "ffmpeg": [],
        "blender": ["Blender.app/Contents/MacOS/Blender"],
    }
    return [Path(prefix) / tool for prefix in ("/opt/homebrew/bin", "/usr/local/bin")] + [
        base / name for base in (Path("/Applications"), Path.home() / "Applications")
        for name in bundles[tool]
    ]


def find_tool(tool, *, root=ROOT, override=None):
    configured = override or local_config(root).get(tool)
    if configured:
        location = Path(configured).expanduser()
        return executable(root / location) or executable(configured)
    if tool == "godot":
        for variable in ("GODOT_EXE", "GODOT4", "GODOT"):
            installed = executable(os.environ.get(variable))
            if installed:
                return installed
        # Never an official Godot from PATH: see scripts/engine/build.py.
        return engine.installed(root)
    on_path = executable(tool)
    if on_path:
        return on_path
    candidates = windows_candidates(tool) if os.name == "nt" else mac_candidates(tool) if sys.platform == "darwin" else []
    return next((found for path in candidates if (found := executable(path))), None)


def require_tool(tool, *, root=ROOT, override=None):
    path = find_tool(tool, root=root, override=override)
    if path is None and tool == "godot" and not override:
        path = engine.install(root)
    if path is None and tool == "godot" and not override:
        raise ValueError("The project's Godot is only built for Windows. Elsewhere, compile the pinned version with "
                         f"precision=double and scripts/engine/double-precision.patch, then set 'godot' in {CONFIG}.")
    if path is None:
        raise ValueError(f"{override or tool} not found. Add it to PATH or set {tool!r} in {CONFIG}.")
    return path


def godot_console(path):
    if os.name == "nt" and not path.stem.endswith("_console"):
        console = path.with_stem(path.stem + "_console")
        if console.is_file():
            return console
    return path


def utf8_console():
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
