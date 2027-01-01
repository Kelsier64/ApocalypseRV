"""Export the ten-minute Windows demo and zip it for players.

Writes .godot/demo/ApocalypseRV-Demo-Windows.zip. --check then plays every part of the demo in the exported
program on an invisible desktop, because an export can lack files that the project folder has.
The export template comes with the project's Godot build, see docs/guides/demo-release.md.
"""

import argparse
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

from agent import hidden_desktop
from agent.tooling import ROOT, godot_console, require_tool, utf8_console

PRESET = "Windows Demo"
OUTPUT = ROOT / ".godot/demo"
FOLDER = OUTPUT / "ApocalypseRV-Demo"
PROGRAM = FOLDER / "ApocalypseRV-Demo.exe"
TEMPLATE = ROOT / ".godot/engine/template_release.exe"
ARCHIVE = OUTPUT / "ApocalypseRV-Demo-Windows.zip"
WORLD = ROOT / "tests/playgrounds/dispatch_demo_world.gd"
LICENSES = {
    "Godot Engine": ROOT / "scripts/demo/GODOT_LICENSE.txt",
    "Noto Sans Mono": ROOT / "assets/fonts/OFL-NotoSansMono.txt",
    "Spleen": ROOT / "assets/fonts/spleen/LICENSE",
}
ERROR = re.compile(r"SCRIPT ERROR:|ERROR:|FAIL|Program crashed")


def errors(text):
    return [line for line in text.splitlines() if ERROR.search(line) and "root certificate store" not in line]


def run_engine(engine, log, *arguments):
    with log.open("wb") as output:
        code = subprocess.call([engine, "--headless", "--path", ROOT, *arguments],
                               stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT)
    found = errors(log.read_text(encoding="utf-8", errors="replace"))
    if code or found:
        raise ValueError("\n".join([f"{arguments[0]} failed with exit code {code}. See {log}", *found[:10]]))


def export(engine):
    if OUTPUT.exists():
        shutil.rmtree(OUTPUT)
    FOLDER.mkdir(parents=True)
    # The preset points at this copy, because its path cannot leave the project.
    TEMPLATE.parent.mkdir(exist_ok=True)
    shutil.copy2(engine.with_name(TEMPLATE.name), TEMPLATE)
    run_engine(engine, OUTPUT / "import.log", "--import")
    run_engine(engine, OUTPUT / "export.log", "--export-release", PRESET, PROGRAM)
    if not PROGRAM.is_file():
        raise ValueError(f"No program was exported. See {OUTPUT / 'export.log'}")
    # Notepad on older Windows needs the BOM to recognise UTF-8.
    readme = (ROOT / "scripts/demo/README.txt").read_text(encoding="utf-8")
    (FOLDER / "README.txt").write_text(readme, encoding="utf-8-sig", newline="\r\n")
    licenses = "\n\n".join(f"===== {name} =====\n\n{path.read_text(encoding='utf-8').strip()}"
                           for name, path in LICENSES.items())
    (FOLDER / "LICENSES.txt").write_text(licenses + "\n", encoding="utf-8", newline="\r\n")


def check():
    """Play each scenario with the capture walk that the playground has."""
    source = WORLD.read_text(encoding="utf-8")
    names = dict(re.findall(r'^const (\w+) := "([^"]+)"', source, re.MULTILINE))
    listed = re.search(r"^const SCENARIOS: PackedStringArray = \[(.+)\]", source, re.MULTILINE).group(1)
    folder = OUTPUT / "check"
    folder.mkdir(exist_ok=True)
    program = Path(shutil.copy2(PROGRAM, folder))  # It writes its captures beside itself, so keep it off the players' folder.
    failed = False
    for scenario in (names[key.strip()] for key in listed.split(",")):
        log = folder / f"{scenario.replace(' ', '-').replace(',', '')}.log"
        code = hidden_desktop.call([program, "--audio-driver", "Dummy", "--fixed-fps", "60", "--log-file", log,
                                    "--", f"--scenario={scenario}", "--capture"])
        text = log.read_text(encoding="utf-8", errors="replace") if log.is_file() else ""
        found = errors(text)
        passed = not code and not found and f"DISPATCH_DEMO_DONE {scenario}" in text
        failed |= not passed
        print(f"{'PASS' if passed else 'FAIL'} {scenario} (exit code {code}, {log})", *found[:10], sep="\n  ", flush=True)
    if failed:
        raise ValueError("The exported demo did not pass")


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", help="Use a specific executable")
    parser.add_argument("--check", action="store_true", help="Play the exported demo before zipping it")
    parser.add_argument("--check-only", action="store_true", help="Play the last export again without a new one")
    args = parser.parse_args()
    try:
        if not args.check_only:
            export(godot_console(require_tool("godot", override=args.godot)))
        if args.check or args.check_only:
            check()
        with zipfile.ZipFile(ARCHIVE, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
            for path in sorted(FOLDER.iterdir()):
                archive.write(path, f"{FOLDER.name}/{path.name}")
        print(f"{ARCHIVE} ({ARCHIVE.stat().st_size / 1e6:.0f} MB)")
    except (OSError, ValueError) as error:
        print(f"export-demo: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
