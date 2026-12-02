"""Edit four W2 landscapes into the trailer's wordless world montage."""

import sys
from pathlib import Path

from promo_edit import (FPS, ROOT, SAMPLE_RATE, complex_filters, encoded_movie, movie_inputs,
                        read_json, run_edit, shot_data, trim_video)
from promo_eyelids import eyelids_filter

CUTS = (0, 160, 320, 480, 840)


def edit(encoder, args):
    shot = shot_data("W2")
    locations = [shot, *shot["variants"]]
    movies, filters = [], []
    # Keep the rail clock continuous across cuts.
    for index, directory in enumerate(args.takes):
        take = read_json(directory / "take.json")
        location = locations[index]
        start = take.get("start_frame")
        if (take["shot"], take["variant"], take["fps"], take["seed"], take["distance"]) != (
            "W2", index, FPS, location["seed"], location["distance"]
        ) or start is None or start < 0:
            raise ValueError(f"Expected W2 variant {index}, seed {location['seed']}, at "
                             f"{location['distance']} m and {FPS} fps in {directory}.")
        movies.append(directory / "take.avi")
        first = int(start) + CUTS[index] + 1
        last = int(start) + CUTS[index + 1] + 1
        filters.append(f"[{index}:v]{trim_video(first, last)},scale=out_range=tv,format=yuv420p[v{index}]")

    blink = eyelids_filter("13.2", "0.34")
    filters += [
        f"[v0][v1][v2][v3]concat=n=4:v=1:a=0,{blink}[picture]",
        "[4:a]atempo=0.72,aformat=sample_rates=48000:channel_layouts=stereo,"
        "afade=t=in:d=0.18,afade=t=out:st=6.5:d=2.25,volume=-6dB[memory]",
        "[5:a]atrim=start=4:end=18,asetpts=PTS-STARTPTS,aformat=sample_rates=48000:channel_layouts=stereo,"
        "highpass=f=65,lowpass=f=850,afade=t=in:d=0.24,afade=t=out:st=13.1:d=0.5,volume=-9dB[wind]",
        "aevalsrc='0.16*(sin(2*PI*57*t)+0.24*sin(2*PI*114*t))*min(t*100,1)*exp(-14*t)':"
        f"s={SAMPLE_RATE}:d=0.55,aformat=channel_layouts=stereo,asplit=3[pulse1][pulse2][pulse3]",
    ]
    for index, frame in enumerate(CUTS[1:4], start=1):
        filters.append(f"[pulse{index}]adelay={frame * SAMPLE_RATE // FPS}S:all=1[beat{index}]")
    filters.append("[wind][memory][beat1][beat2][beat3]amix=inputs=5:duration=first:normalize=0[sound]")
    movies += [ROOT / "assets/audio/promo/memory_intro.wav", ROOT / "assets/audio/weather/wind_breeze.ogg"]
    encoded_movie(encoder, [*movie_inputs(movies), *complex_filters(filters), "-t", str(CUTS[-1] / FPS)],
                  args.output_directory, "promo-scene-19-review.mp4")


if __name__ == "__main__":
    sys.exit(run_edit(__doc__, "promo-scene-19",
                      lambda parser: parser.add_argument("--takes", nargs=4, required=True, type=Path), edit))
