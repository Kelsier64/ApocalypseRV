"""Record a creature's clips from the player's view and from the side, as one MP4.

    uv run scripts/agent/creature-video.py Raker idle walk@1.13 chase@2.3 attack_left

A clip with @<m/s> walks up to the player at that speed. Other loops run in place, and a
single action plays once at full and once at half speed. The left half is the game's own light
with the default filter, the right half a daylight side view with the player for scale.
review_creatures.gd plays the clips, Godot's movie writer records them and Blender encodes the MP4.
"""
import argparse
import sys
from pathlib import Path

import movie
from tooling import ROOT, utf8_console

FPS = 30


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("creature", help="a name from the creatures table in review_creatures.gd")
    parser.add_argument("clips", nargs="+", help="clip names, with @<m/s> for movement")
    parser.add_argument("--model", help="show this imported GLB (res://...) instead, such as a blockout")
    parser.add_argument("--out", type=Path, help="default .godot/creature-review/<creature>.mp4")
    args = parser.parse_args()
    target = (args.out or ROOT / f".godot/creature-review/{args.creature.lower()}.mp4").resolve()
    review = [f"--only={args.creature}", "--video=" + ",".join(args.clips)]
    if args.model:
        review.append(f"--model={args.model}")
    try:
        movie.film(target, ["-s", "res://scripts/agent/review_creatures.gd"], review, FPS)
    except ValueError as error:
        print(f"creature-video: {error}", file=sys.stderr)
        return 1
    print(f"Video: {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
