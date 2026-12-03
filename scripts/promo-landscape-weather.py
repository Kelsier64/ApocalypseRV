"""Cut the five W5 drives, changing terrain and weather together."""

import sys
from pathlib import Path

from promo_edit import (FPS, SAMPLE_RATE, complex_filters, encoded_movie, matching_frames,
                        movie_inputs, read_json, run_edit, shot_data, take_cue, trim_audio, trim_video)


def edit(encoder, args):
    shot = shot_data("W5")
    locations = [shot, *shot["variants"]]
    overlap = SAMPLE_RATE // FPS
    movies, filters = [], []
    total_frames = 0
    for index, (directory, location) in enumerate(zip(args.takes, locations, strict=True)):
        take = read_json(directory / "take.json")
        if (take["shot"], take["variant"], take["fps"], take["seed"], take["distance"]) != (
            "W5", index, FPS, location["seed"], location["distance"]
        ):
            raise ValueError(f"Expected W5 variant {index}, seed {location['seed']}, at "
                             f"{location['distance']} m and {FPS} fps in {directory}.")
        first, frames = matching_frames(take, location["timeline"], "cut_in", "cut_out", FPS,
                                        f"The W5 drive in {directory}")
        total_frames += frames
        last = first + frames
        # Smooth each audio splice over one video frame, centred on the cut.
        first_sample = first * overlap - (overlap // 2 if index > 0 else 0)
        last_sample = last * overlap + (overlap // 2 if index < len(locations) - 1 else 0)
        movies.append(directory / "take.avi")
        filters += [f"[{index}:v]{trim_video(first, last)},scale=out_range=tv,format=yuv420p[v{index}]",
                    f"[{index}:a]aresample={SAMPLE_RATE},{trim_audio(first_sample, last_sample)}[a{index}]"]

    labels = "".join(f"[v{index}]" for index in range(len(locations)))
    filters.append(f"{labels}concat=n={len(locations)}:v=1:a=0[picture]")
    audio = "a0"
    for index in range(1, len(locations)):
        filters.append(f"[{audio}][a{index}]acrossfade=ns={overlap}:c1=qsin:c2=qsin[mix{index}]")
        audio = f"mix{index}"
    timeline = locations[-1]["timeline"]
    blink = take_cue(timeline, "do", "eyes")["at"]
    end = take_cue(timeline, "name", "cut_out")["at"]
    fade = total_frames / FPS - (end - blink)
    filters.append(f"[{audio}]highpass=f=55,volume=8dB,afade=t=in:d=0.22,afade=t=out:st={fade:.3f}:d=0.52[sound]")
    encoded_movie(encoder, [*movie_inputs(movies), *complex_filters(filters)],
                  args.output_directory, "promo-landscape-weather-sync.mp4")


if __name__ == "__main__":
    sys.exit(run_edit(__doc__, "promo-landscape-weather",
                      lambda parser: parser.add_argument("--takes", nargs=5, required=True, type=Path), edit))
