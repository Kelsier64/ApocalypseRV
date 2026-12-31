"""Record a Godot run frame by frame and turn it into an MP4 with its sound.

Shared by creature-video.py and promo-video.py. Godot's movie writer saves lossless frames and a WAV, and
Blender, which carries its own encoder, joins them. The frames are deleted once the MP4 stands.
"""
import json
import shutil
import subprocess
import sys
from pathlib import Path

from tooling import ROOT, require_tool

FRAME = "frame.png"  # The movie writer numbers it: frame00000000.png, with the sound in frame.wav.
# Runs inside Blender. Every kept range of frames follows the one before it.
ENCODE = """
import bpy, json, sys
from pathlib import Path
job = json.loads(sys.argv[-1])
frames = sorted(Path(job["frames"]).glob("frame*.png"))
sound = Path(job["frames"]) / "frame.wav"
scene = bpy.context.scene
scene.render.fps = job["fps"]
strips = scene.sequence_editor_create().strips
at = 1
for index, (first, last) in enumerate(job["ranges"] or [[0, len(frames)]]):
    kept = frames[first:last]
    if not kept:
        raise SystemExit(f"no frames between {first} and {last} of {len(frames)}")
    picture = strips.new_image(f"picture{index}", str(kept[0]), 1, at)
    for frame in kept[1:]:
        picture.elements.append(frame.name)
    if sound.is_file():
        heard = strips.new_sound(f"sound{index}", str(sound), 2 + index % 2, at - first)
        heard.frame_final_start = at
        heard.frame_final_end = at + len(kept)
    at += len(kept)
scene.frame_start, scene.frame_end = 1, at - 1
size = strips[0].elements[0]
render = scene.render
render.resolution_x, render.resolution_y = size.orig_width, size.orig_height
render.resolution_percentage = 100
scene.view_settings.view_transform = "Standard"
if hasattr(render.image_settings, "media_type"):
    render.image_settings.media_type = "VIDEO"
render.image_settings.file_format = "FFMPEG"
render.ffmpeg.format = "MPEG4"
render.ffmpeg.codec = "H264"
render.ffmpeg.constant_rate_factor = "HIGH"
render.ffmpeg.audio_codec = "AAC"
render.ffmpeg.audio_bitrate = 256
render.use_file_extension = False
render.filepath = job["target"]
bpy.ops.render.render(animation=True)
"""


def film(target, engine_args, user_args, fps, trimmed=False):
    """Record one run into `target`. A trimmed run writes the frame ranges to keep into its --cuts file."""
    blender = require_tool("blender")
    target = Path(target).resolve()
    frames = target.with_suffix(".frames")
    shutil.rmtree(frames, ignore_errors=True)
    frames.mkdir(parents=True)
    target.unlink(missing_ok=True)
    cuts = frames / "cuts.json"
    code = subprocess.call([sys.executable, ROOT / "scripts/agent/launch-godot.py", "--hidden", "--",
                            "--write-movie", frames / FRAME, "--fixed-fps", str(fps),
                            "--log-file", target.with_suffix(".log"), *engine_args,
                            "--", *user_args, *([f"--cuts={cuts}"] if trimmed else [])])
    if code or not any(frames.glob("frame*.png")) or trimmed and not cuts.is_file():
        raise ValueError(f"the recording failed with exit code {code}. See {target.with_suffix('.log')}")
    job = {"frames": str(frames), "target": str(target), "fps": fps,
           "ranges": json.loads(cuts.read_text(encoding="utf-8")) if trimmed else []}
    result = subprocess.run([blender, "--background", "--factory-startup", "--python-exit-code", "1",
                             "--python-expr", ENCODE, "--", json.dumps(job)],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
    if result.returncode or not target.is_file():
        raise ValueError(f"Blender could not encode {frames}\n{result.stdout[-2000:]}{result.stderr[-2000:]}")
    shutil.rmtree(frames)
    return target
