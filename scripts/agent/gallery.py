# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow>=11,<14"]
# ///
"""Re-shoot ApocalypseRV's reference gallery or check the age of its frames."""

import argparse
import io
import json
import os
from datetime import datetime, timezone
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from tooling import ROOT, utf8_console

GALLERY = ROOT / "docs/reference/gallery"
MANIFEST = GALLERY / "manifest.json"
SCRATCH = ROOT / ".godot/gallery"
RESOLUTION = (1920, 1080)
TARGET_BYTES = 300_000
MAX_BYTES = 500_000


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True, encoding="utf-8").strip()


def encode(raw):
    from PIL import Image

    with Image.open(raw) as source:
        image = source.convert("RGB")
    if image.size != RESOLUTION:
        raise ValueError(f"expected {RESOLUTION}, got {image.size}")
    for quality in range(95, 29, -2):
        buffer = io.BytesIO()
        image.save(buffer, format="JPEG", quality=quality, optimize=True, subsampling=0)
        if buffer.tell() <= TARGET_BYTES:
            break
    if buffer.tell() > MAX_BYTES:
        raise ValueError(f"JPEG exceeds {MAX_BYTES} bytes")
    return buffer.getvalue()


def capture(shot, godot):
    # A fresh directory also keeps an old PNG from satisfying a failed capture.
    scratch = Path(tempfile.mkdtemp(prefix=f"{shot['id']}-", dir=SCRATCH))
    raw = scratch / "frame.png"
    profile = scratch / "profile"
    profile.mkdir()
    environment = dict(os.environ, APPDATA=str(profile), XDG_DATA_HOME=str(profile))
    launcher = [sys.executable, str(ROOT / "scripts/agent/launch-godot.py"), "--hidden"]
    if godot:
        launcher += ["--godot", godot]
    launch_log = scratch / "launcher.log"
    command = [*launcher, "--", "--resolution", "1920x1080", "--windowed", "--fixed-fps", "60",
               "--log-file", str(scratch / "godot.log"), "res://" + shot["scene"], "--",
               *shot["args"], f"--gallery-shot={shot['id']}", f"--gallery-output={raw.as_posix()}"]
    try:
        with launch_log.open("wb") as log:
            subprocess.run(command, cwd=ROOT, env=environment, stdout=log, stderr=subprocess.STDOUT,
                           check=True, timeout=240)
        return encode(raw)
    except subprocess.TimeoutExpired as error:
        raise ValueError(f"Godot timed out after {error.timeout}s. Logs in {scratch.relative_to(ROOT)}") from error
    except subprocess.CalledProcessError as error:
        raise ValueError(f"Godot exited with code {error.returncode}. Logs in {scratch.relative_to(ROOT)}") from error
    except (OSError, ValueError) as error:
        raise ValueError(f"{error}. Logs in {scratch.relative_to(ROOT)}") from error


def replace_file(path, contents):
    with tempfile.NamedTemporaryFile(dir=SCRATCH, delete=False) as temporary:
        temporary.write(contents)
    temporary_path = Path(temporary.name)
    try:
        temporary_path.replace(path)
    finally:
        temporary_path.unlink(missing_ok=True)


def lock_shoot(lock):
    """Hold the OS lock until this command closes the file, including on failure."""
    try:
        if os.name == "nt":
            import msvcrt
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError as error:
        raise ValueError("another gallery shoot is already running") from error


def shoot(manifest, ids, godot):
    by_id = {shot["id"]: shot for shot in manifest["shots"]}
    unknown = set(ids) - by_id.keys()
    if unknown:
        raise ValueError(f"unknown shot(s): {', '.join(sorted(unknown))}")
    commit = git("merge-base", "HEAD", "origin/main")
    started = time.monotonic()
    failed = []
    selected = [by_id[shot_id] for shot_id in dict.fromkeys(ids)] if ids else manifest["shots"]
    for shot in selected:
        shot_id = shot["id"]
        start = time.monotonic()
        try:
            jpeg = capture(shot, godot)
        except ValueError as error:
            print(f"{shot_id}: {error}", file=sys.stderr, flush=True)
            failed.append(shot_id)
            continue
        replace_file(GALLERY / f"{shot_id}.jpg", jpeg)
        shot.update(commit=commit, date=datetime.now(timezone.utc).date().isoformat())
        replace_file(MANIFEST, (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
        print(f"{shot_id}: {len(jpeg):,} bytes in {time.monotonic() - start:.1f}s", flush=True)
    print(f"Captured {len(selected) - len(failed)}/{len(selected)} in {time.monotonic() - started:.1f}s.")
    return int(bool(failed))


def check(manifest):
    stale = 0
    for shot in manifest["shots"]:
        shot_id = shot["id"]
        if not shot["commit"] or not (GALLERY / f"{shot_id}.jpg").is_file():
            print(f"{shot_id}: missing capture")
            stale += 1
            continue
        history = git("log", "--format=%s", f"{shot['commit']}..HEAD", "--",
                      *manifest["shared_sources"], *shot["sources"]).splitlines()
        if history:
            count = len(history)
            print(f"{shot_id}: {count} {'commit' if count == 1 else 'commits'}. Newest: {history[0]}")
            stale += 1
    print(f"{stale} of {len(manifest['shots'])} images may be stale.")
    return 0


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    shoot_parser = commands.add_parser("shoot", help="Re-shoot all images or just the given IDs")
    shoot_parser.add_argument("ids", metavar="id", nargs="*")
    shoot_parser.add_argument("--godot", help="Override the discovered Godot executable")
    commands.add_parser("check", help="List potentially outdated images")
    args = parser.parse_args()
    try:
        if args.command == "shoot":
            SCRATCH.mkdir(parents=True, exist_ok=True)
            with (SCRATCH / "shoot.lock").open("a+b") as lock:
                lock_shoot(lock)
                return shoot(json.loads(MANIFEST.read_text(encoding="utf-8")), args.ids, args.godot)
        return check(json.loads(MANIFEST.read_text(encoding="utf-8")))
    except (KeyError, OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"gallery: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
