"""Render the fixed scene views and probe visible geometry against collision."""

import argparse
import re
import sys
from pathlib import Path

import hidden_desktop
from tooling import ROOT, godot_console, read_json, require_tool, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scene", required=True)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--eye", action="append", default=[], help="position:target as x,y,z:x,y,z")
    parser.add_argument("--focus")
    parser.add_argument("--clay", action="store_true")
    parser.add_argument("--live-physics", action="store_true", help="Keep a rigid scene root moving during capture")
    parser.add_argument("--no-ground", action="store_true")
    parser.add_argument("--no-probe", action="store_true")
    parser.add_argument("--size", default="1280x720")
    parser.add_argument("--call", help="Method and arguments to call before the scene enters the tree")
    parser.add_argument("--project", type=Path, default=ROOT)
    parser.add_argument("--godot")
    args = parser.parse_args()
    root = args.project.resolve()
    output = (args.out or root / ".godot/scene-review" / Path(args.scene).stem).resolve()
    try:
        engine = godot_console(require_tool("godot", override=args.godot))
        output.mkdir(parents=True, exist_ok=True)
        log = output / "godot.log"
        log.unlink(missing_ok=True)
        user_args = [f"--scene={args.scene}", f"--out={output}", f"--size={args.size}"]
        user_args += [f"--eye={eye.strip()}" for group in args.eye for eye in group.split(";") if eye.strip()]
        user_args += [f"--{key}={value}" for key in ("focus", "call") if (value := getattr(args, key))]
        user_args += ["--" + key.replace("_", "-") for key in ("clay", "no_ground", "no_probe", "live_physics") if getattr(args, key)]
        code = hidden_desktop.call([engine, "--path", root, "--log-file", log, "-s",
                                    "res://scripts/agent/review_scene.gd", "--", *user_args])
        errors = [line for line in log.read_text(encoding="utf-8", errors="replace").splitlines()
                  if re.search(r"SCRIPT ERROR:|^ERROR:", line) and "root certificate store" not in line] if log.is_file() else []
        if code or errors:
            print("\n".join(errors), file=sys.stderr)
            raise ValueError(f"Godot failed (exit {code}); log: {log}")
        for image in sorted(output.glob("*.png")):
            print(image)
        report_path = output / "review.json"
        probe = read_json(report_path).get("probe")
        if probe:
            visual = probe["visual_only"]
            collision = probe["collision_only"]
            print(f"Probe: {probe['rays']} rays; visual only {visual['hits']} hits in {visual['clusters']} places; "
                  f"collision only {collision['hits']} hits in {collision['clusters']} places")
        print(f"Report: {report_path}")
    except (OSError, ValueError) as error:
        print(f"review-scene: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
