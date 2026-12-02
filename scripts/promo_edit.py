"""Shared input and export helpers for the promo edits."""

import argparse
import subprocess
import sys
from pathlib import Path

from agent.tooling import ROOT, read_json, require_tool, utf8_console

FPS = 60
SAMPLE_RATE = 48_000
H264_AAC = ["-c:v", "libx264", "-preset", "fast", "-crf", "18", "-c:a", "aac",
            "-b:a", "192k", "-movflags", "+faststart"]


def shot_data(shot):
    return read_json(ROOT / "tests/playgrounds/promo/shots" / f"{shot}.json")


def take_cue(timeline, key, value):
    return next((entry for entry in timeline if entry.get(key) == value), {})


def movie_inputs(paths):
    return [part for path in paths for part in ("-i", path.resolve(strict=True))]


def trim_video(first, last):
    return f"trim=start_frame={first}:end_frame={last},setpts=PTS-STARTPTS"


def trim_audio(first, last):
    return f"atrim=start_sample={first}:end_sample={last},asetpts=PTS-STARTPTS"


def matching_frames(take, timeline, start, end, fps, description):
    cue_start = take_cue(timeline, "name", start)
    cue_end = take_cue(timeline, "name", end)
    marker_start = take_cue(take["markers"], "name", start).get("frame")
    marker_end = take_cue(take["markers"], "name", end).get("frame")
    frames = round((cue_end["at"] - cue_start["at"]) * fps)
    if marker_start is None or marker_end is None or marker_start < 0 or abs(marker_end - marker_start - frames) > 1:
        raise ValueError(f"{description} is missing the expected {start} and {end} markers.")
    return int(marker_start) + 1, frames


def encoded_movie(encoder, arguments, output, name):
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    command = [encoder, "-nostdin", "-y", "-hide_banner", "-loglevel", "warning",
               *arguments, *H264_AAC, name]
    code = subprocess.call(command, cwd=output)
    if code:
        raise ValueError(f"FFmpeg exited with code {code}.")
    print((output / name).resolve(strict=True))


def complex_filters(filters, picture="[picture]", sound="[sound]"):
    return ["-filter_complex_threads", "2", "-filter_complex", ";".join(filters),
            "-map", picture, "-map", sound]


def run_edit(description, output_directory, add_arguments, edit):
    utf8_console()
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("--output-directory", default=Path(".godot") / output_directory, type=Path)
    parser.add_argument("--ffmpeg")
    add_arguments(parser)
    args = parser.parse_args()
    try:
        edit(require_tool("ffmpeg", override=args.ffmpeg), args)
    except (OSError, ValueError, KeyError) as error:
        print(f"{output_directory}: {error}", file=sys.stderr)
        return 1
    return 0
