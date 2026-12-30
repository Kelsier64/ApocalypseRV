"""Record a creature's clips from the player's view and from the side, as one MP4.

    uv run scripts/agent/creature-video.py Raker idle walk@1.13 chase@2.3 attack_left

A clip with @<m/s> walks up to the player at that speed. Other loops run in place, and a
single action plays once at full and once at half speed. The left half is the game's own light
with the default filter, the right half a daylight side view with the player for scale.
review_creatures.gd plays the clips, Godot's movie writer records them and Blender encodes the MP4.
"""
import argparse
import subprocess
import sys
from pathlib import Path

from tooling import ROOT, require_tool, utf8_console

FPS = 30
# Runs inside Blender, which carries its own video encoder.
ENCODE = """
import bpy, sys
source, target = sys.argv[-2:]
scene = bpy.context.scene
strip = scene.sequence_editor_create().strips.new_movie("clip", source, 1, 1)
scene.frame_end = strip.frame_final_duration
render = scene.render
render.resolution_x, render.resolution_y = strip.elements[0].orig_width, strip.elements[0].orig_height
render.resolution_percentage = 100
render.fps = %d
scene.view_settings.view_transform = "Standard"
if hasattr(render.image_settings, "media_type"):
    render.image_settings.media_type = "VIDEO"
render.image_settings.file_format = "FFMPEG"
render.ffmpeg.format = "MPEG4"
render.ffmpeg.codec = "H264"
render.ffmpeg.constant_rate_factor = "HIGH"
render.use_file_extension = False
render.filepath = target
bpy.ops.render.render(animation=True)
""" % FPS


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("creature", help="a name from the creatures table in review_creatures.gd")
    parser.add_argument("clips", nargs="+", help="clip names, with @<m/s> for movement")
    parser.add_argument("--model", help="show this imported GLB (res://...) instead, such as a blockout")
    parser.add_argument("--out", type=Path, help="default .godot/creature-review/<creature>.mp4")
    args = parser.parse_args()
    target = (args.out or ROOT / f".godot/creature-review/{args.creature.lower()}.mp4").resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    movie = target.with_suffix(".avi")
    for old in (movie, target):
        old.unlink(missing_ok=True)
    try:
        blender = require_tool("blender")
    except ValueError as error:
        print(f"creature-video: {error}", file=sys.stderr)
        return 1
    review = [f"--only={args.creature}", "--video=" + ",".join(args.clips)]
    if args.model:
        review.append(f"--model={args.model}")
    code = subprocess.call([sys.executable, ROOT / "scripts/agent/launch-godot.py", "--hidden", "--",
                            "--write-movie", movie, "--fixed-fps", str(FPS),
                            "-s", "res://scripts/agent/review_creatures.gd", "--", *review])
    if code or not movie.is_file():
        print("creature-video: the recording failed", file=sys.stderr)
        return code or 1
    result = subprocess.run([blender, "--background", "--factory-startup", "--python-exit-code", "1",
                             "--python-expr", ENCODE, "--", movie, target],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
    if result.returncode or not target.is_file():
        print(f"creature-video: Blender could not encode {movie}\n{result.stdout[-2000:]}{result.stderr[-2000:]}", file=sys.stderr)
        return 1
    movie.unlink()
    print(f"Video: {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
