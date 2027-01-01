"""Record a promotional shot of the game as an MP4 without HUD.

    uv run scripts/agent/promo-video.py strike-run
    uv run scripts/agent/promo-video.py station-tour --final

Drafts are 1280x720 at 30 frames a second, --final is 1920x1080 at 60. tests/playgrounds/promo_stage.gd
stages the shots and says which frames to keep.
"""
import argparse
import sys
from pathlib import Path

import movie
from tooling import ROOT, utf8_console

SHOTS = ("strike-run", "station-tour")


def size(text):
    width, _, height = text.partition("x")
    return int(width), int(height)


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("shot", choices=SHOTS)
    parser.add_argument("--final", action="store_true", help="full size and frame rate")
    parser.add_argument("--size", type=size, help="WIDTHxHEIGHT, such as 1080x1920 for a vertical video")
    parser.add_argument("--look", choices=("clean", "game"), default="clean",
                        help="full-resolution picture, or the game's own 540 lines outdoors")
    parser.add_argument("--angle", help="hold one camera angle for the whole shot")
    parser.add_argument("--out", type=Path, help="default .godot/promo/<shot>.mp4")
    args = parser.parse_args()
    target = args.out or ROOT / f".godot/promo/{args.shot}{'-final' if args.final else ''}.mp4"
    width, height = args.size or ((1920, 1080) if args.final else (1280, 720))
    stage = [f"--shot={args.shot}", f"--look={args.look}", f"--size={width}x{height}"]
    if args.angle:
        stage.append(f"--angle={args.angle}")
    try:
        movie.film(target, ["res://tests/playgrounds/promo_stage.tscn"], stage, 60 if args.final else 30,
                   trimmed=True)
    except ValueError as error:
        print(f"promo-video: {error}", file=sys.stderr)
        return 1
    print(f"Video: {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
