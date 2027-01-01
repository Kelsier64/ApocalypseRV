"""Find or download the project's own Godot build, which scripts/engine/build.py makes.

The build is the pinned Godot with double-precision coordinates. Every checkout on a machine shares one copy.
"""

import hashlib
import json
import os
import shutil
import tempfile
import urllib.request
import zipfile
from pathlib import Path

MANIFEST = "scripts/engine/engine.json"


def manifest(root):
    path = root / MANIFEST
    return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else None


def home(release):
    # Not under AppData: packaged apps such as Claude see a private copy of new folders there.
    return Path.home() / ".cache/apocalypse-rv" / release


def installed(root):
    """The downloaded engine of this checkout, or None."""
    engine = manifest(root)
    if engine is None or os.name != "nt":
        return None
    path = home(engine["release"]) / "godot.exe"
    return path if path.is_file() else None


def install(root):
    """Download the engine unless it is there. Returns None where no build exists."""
    found = installed(root)
    engine = manifest(root)
    if found or engine is None or os.name != "nt":
        return found
    target = home(engine["release"])
    url = f"https://github.com/{engine['repository']}/releases/download/{engine['release']}/{engine['archive']}"
    print(f"Downloading the project's Godot build to {target}", flush=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as directory:
        archive = Path(directory) / engine["archive"]
        with urllib.request.urlopen(url, timeout=60) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output)
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        if digest != engine["sha256"]:
            raise ValueError(f"{url} has SHA-256 {digest}, but {MANIFEST} expects {engine['sha256']}")
        unpacked = Path(directory) / "engine"
        with zipfile.ZipFile(archive) as files:
            files.extractall(unpacked)
        try:
            unpacked.rename(target)
        except OSError:
            # Another checkout finished the same download first.
            if installed(root) is None:
                raise
    return installed(root)


def check_version(root, version):
    """Reject official builds: they flicker far from the origin and generate slightly different worlds."""
    expected = f"{(root / '.godot-version').read_text(encoding='utf-8').strip()}.stable.double."
    if not version.startswith(expected):
        raise ValueError(f"Expected the project's Godot build {expected}*, found {version}. "
                         "Remove the godot entry from tools.local.json or the --godot flag to use it.")
