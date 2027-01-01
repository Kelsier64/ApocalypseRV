"""Find the Codex CLI on PATH or inside the installed Codex desktop app."""

import os
import shutil
import sys
from pathlib import Path


def find_codex():
    on_path = shutil.which("codex")
    if on_path:
        return Path(on_path).resolve()
    if os.name == "nt":
        local = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData/Local")
        candidates = list((local / "OpenAI/Codex/bin").glob("*/codex.exe"))
        candidates += [root / "app/resources/codex.exe" for root in packaged_roots("OpenAI.Codex_")]
        candidates.sort(key=modified_time, reverse=True)
    elif sys.platform == "darwin":
        candidates = [Path(prefix) / "codex" for prefix in ("/opt/homebrew/bin", "/usr/local/bin")]
        candidates += [base / "Codex.app/Contents/Resources/codex"
                       for base in (Path("/Applications"), Path.home() / "Applications")]
    else:
        candidates = []
    return next((path.resolve() for path in candidates if path.is_file() and os.access(path, os.X_OK)), None)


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
