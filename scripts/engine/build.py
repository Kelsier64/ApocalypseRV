"""Build the project's Godot: the pinned version with double-precision coordinates.

Official builds store positions as 32-bit floats, so parts of the RV shift and flicker a few kilometres from the
world origin. This builds the same source with precision=double and double-precision.patch, for 64-bit Windows.
The compiler is a pinned portable one, so nothing has to be installed. Writes the archive that engine.json names.
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ENGINE = json.loads((HERE / "engine.json").read_text(encoding="utf-8"))
SOURCE = "https://github.com/godotengine/godot.git"
SCONS = "scons==4.11.1"
COMPILER = "llvm-mingw-20261215-ucrt-x86_64"
COMPILER_URL = f"https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/{COMPILER}.zip"
COMPILER_SHA256 = "3a8a99a53ba23f48e8f9c41214e3170a97aeb1b0b7d9dd2eb4e2c514669a2797"
# The game renders with Vulkan. The switched-off drivers would each need another SDK.
OPTIONS = ["platform=windows", "arch=x86_64", "precision=double", "production=yes", "lto=thin", "use_mingw=yes",
           "use_llvm=yes", "d3d12=no", "angle=no", "accesskit=no", "winrt=no", "debug_symbols=no"]


def run(*command, **options):
    subprocess.run([str(part) for part in command], check=True, **options)


def compiler(work):
    home = work / COMPILER
    if not home.is_dir():
        archive = work / "compiler.zip"
        urllib.request.urlretrieve(COMPILER_URL, archive)
        found = hashlib.sha256(archive.read_bytes()).hexdigest()
        if found != COMPILER_SHA256:
            raise ValueError(f"The compiler archive has SHA-256 {found}, expected {COMPILER_SHA256}")
        with zipfile.ZipFile(archive) as files:
            files.extractall(work)
        archive.unlink()
    return home


def checkout(work):
    source = work / "godot"
    if not source.is_dir():
        run("git", "init", "-q", source)
        run("git", "-C", source, "config", "core.autocrlf", "false")
        run("git", "-C", source, "fetch", "-q", "--depth", "1", SOURCE, ENGINE["commit"])
    run("git", "-C", source, "checkout", "-q", "--force", ENGINE["commit"])
    run("git", "-C", source, "apply", HERE / "double-precision.patch")
    return source


def build(work, jobs):
    home, source = compiler(work), checkout(work)
    environment = os.environ | {"PATH": f"{home / 'bin'}{os.pathsep}{os.environ['PATH']}"}
    for target in ("editor", "template_release"):
        run("uvx", "--from", SCONS, "scons", f"-j{jobs}", f"target={target}", f"mingw_prefix={home}", *OPTIONS,
            cwd=source, env=environment)
    return source


def pack(source, output):
    editor = "godot.windows.editor.double.x86_64.llvm"
    files = {
        "godot.exe": source / f"bin/{editor}.exe",
        "godot_console.exe": source / f"bin/{editor}.console.exe",
        "template_release.exe": source / "bin/godot.windows.template_release.double.x86_64.llvm.exe",
        "LICENSE.txt": source / "LICENSE.txt",
        "COPYRIGHT.txt": source / "COPYRIGHT.txt",
    }
    output.mkdir(parents=True, exist_ok=True)
    archive = output / ENGINE["archive"]
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as packed:
        for name, path in files.items():
            packed.write(path, name)
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    print(f"{archive} ({archive.stat().st_size / 1e6:.0f} MB)\nsha256 {digest}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, default=ROOT / ".godot/engine-build",
                        help="Keeps the compiler and the source between builds (about 5 GB)")
    parser.add_argument("--jobs", type=int, default=os.cpu_count())
    args = parser.parse_args()
    if os.name != "nt" or shutil.which("git") is None or shutil.which("uvx") is None:
        print("build: needs Windows with git and uv on PATH", file=sys.stderr)
        return 1
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    try:
        pack(build(work, args.jobs), work / "output")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"build: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
