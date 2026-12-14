"""Open the promo world for a live or unattended take."""

import argparse
import os
import re
import subprocess
import sys
from datetime import datetime

from agent.tooling import ROOT, godot_console, read_json, require_tool, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--shot", default="R2", type=str.upper)
    parser.add_argument("--variant", default=0, type=int)
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--movie", action="store_true")
    parser.add_argument("--exterior", action="store_true")
    parser.add_argument("--format", default="avi", type=str.lower, choices=("avi", "png"))
    parser.add_argument("--fps", default=60, type=int)
    parser.add_argument("--window-resolution", default="1920x1080")
    parser.add_argument("--fullscreen", action="store_true")
    parser.add_argument("--godot")
    args = parser.parse_args()
    if not re.fullmatch(r"[BODRWT][1-9]", args.shot):
        parser.error("--shot must be a supported shot ID, such as R2")
    if not 0 <= args.variant <= 9 or not 1 <= args.fps <= 120:
        parser.error("--variant must be 0–9 and --fps must be 1–120")
    if not re.fullmatch(r"[1-9]\d*x[1-9]\d*", args.window_resolution):
        parser.error("--window-resolution must be WIDTHxHEIGHT")
    if args.movie and not args.preview:
        parser.error("Movie Maker runs slower than real time. Record live takes with OBS or add --preview.")
    if args.exterior and not args.preview:
        parser.error("--exterior requires --preview. In a live take use Follow in the panel (F2) or F4.")
    try:
        config = ROOT / "tests/playgrounds/promo/shots" / f"{args.shot}.json"
        if not config.is_file():
            raise ValueError(f"Unknown shot {args.shot}")
        shot = read_json(config)
        if shot.get("live_only") and args.preview:
            raise ValueError(f"Shot {args.shot} requires live player input. Run without --preview or --movie.")
        variants = len(shot.get("variants", []))
        if args.variant > variants:
            raise ValueError(f"Shot {args.shot} has variants 0 to {variants}")
        engine = godot_console(require_tool("godot", override=args.godot))
        label = f"{args.shot}-v{args.variant}" if args.variant else args.shot
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
        take = ROOT / ".godot/promo-captures" / f"{label}-{stamp}-{os.getpid()}"
        take.mkdir(parents=True)
        # A direct scene launch does not update imported assets or the GDScript class cache.
        import_log = take / "import.log"
        print("Checking Godot project imports...", flush=True)
        with import_log.open("wb") as log:
            imported = subprocess.run([engine, "--path", ROOT, "--headless", "--import"],
                                      stdout=log, stderr=subprocess.STDOUT)
        # Godot's editor can report import errors and still exit successfully.
        import_output = import_log.read_text(encoding="utf-8", errors="replace")
        if imported.returncode or re.search(r"^(?:SCRIPT ERROR|ERROR):", import_output, re.MULTILINE):
            raise ValueError(f"Godot project import failed. See {import_log}")
        command = [engine, "--path", ROOT, "--resolution", args.window_resolution, "--log-file", take / "godot.log",
                   "--fullscreen" if args.fullscreen else "--windowed"]
        if args.movie:
            output = take / f"take.{args.format}"
            command += ["--write-movie", output, "--fixed-fps", str(args.fps)]
            print(f"Recording to {output} (the take starts at the frame in take.json)")
        command += ["res://tests/playgrounds/promo/promo_world.tscn", "--", f"--shot={args.shot}",
                    f"--variant={args.variant}", f"--take-dir={take}", f"--capture-fps={args.fps}"]
        command += [f"--{flag}" for flag in ("preview", "exterior") if getattr(args, flag)]
        print(f"Take files: {take}", flush=True)
        if not args.preview:
            print("Press F2 in the game for the shot list and controls.", flush=True)
        return subprocess.call(command)
    except (OSError, ValueError) as error:
        print(f"promo-capture: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
