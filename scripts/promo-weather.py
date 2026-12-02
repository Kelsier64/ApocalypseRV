"""Trim the uninterrupted W4 weather drive between its start and end markers."""

import sys
from pathlib import Path

from promo_edit import (SAMPLE_RATE, encoded_movie, matching_frames, movie_inputs, read_json,
                        run_edit, shot_data, take_cue, trim_audio, trim_video)


def edit(encoder, args):
    shot = shot_data("W4")
    take = read_json(args.take / "take.json")
    fps = int(take["fps"])
    if (take["shot"], take["variant"], take["seed"], take["distance"]) != (
        "W4", 0, shot["seed"], shot["distance"]
    ) or not 1 <= fps <= 120:
        raise ValueError(f"Expected a W4 drive at seed {shot['seed']}, {shot['distance']} m in {args.take}.")
    timeline = shot["timeline"]
    first, frames = matching_frames(take, timeline, "weather_start", "weather_end", fps, f"The W4 drive in {args.take}")
    last = first + frames
    audio = trim_audio(round(first * SAMPLE_RATE / fps), round(last * SAMPLE_RATE / fps))
    start = take_cue(timeline, "name", "weather_start")["at"]
    blink = take_cue(timeline, "do", "eyes")["at"]
    picture = trim_video(first, last) + ",scale=out_range=tv,format=yuv420p"
    sound = (f"aresample={SAMPLE_RATE},{audio},highpass=f=55,lowpass=f=4000,volume=8dB,"
             f"afade=t=in:d=0.22,afade=t=out:st={blink - start:.3f}:d=0.44")
    encoded_movie(encoder, [*movie_inputs([args.take / "take.avi"]), "-vf", picture, "-af", sound],
                  args.output_directory, "promo-weather-review.mp4")


if __name__ == "__main__":
    sys.exit(run_edit(__doc__, "promo-weather",
                      lambda parser: parser.add_argument("--take", required=True, type=Path), edit))
