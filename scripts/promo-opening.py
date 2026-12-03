"""Edit the two T1 captures into the first three trailer scenes."""

import sys
from pathlib import Path

from promo_edit import (FPS, ROOT, SAMPLE_RATE, complex_filters, encoded_movie, movie_inputs,
                        read_json, run_edit, shot_data, take_cue, trim_audio, trim_video)

SUBTITLE_HEADER = """[Script Info]
ScriptType: v4.00+
PlayResX: 1280
PlayResY: 720

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Dispatch,Arial,34,&H00F8F8F8,&H00F8F8F8,&H000B0B0B,&H64000000,0,0,0,0,100,100,0,0,1,2,0,2,56,56,38,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""


def timestamp(seconds):
    centiseconds = round(seconds * 1000) // 10
    minutes, remainder = divmod(centiseconds, 6000)
    hours, minutes = divmod(minutes, 60)
    seconds, remainder = divmod(remainder, 100)
    return f"{hours}:{minutes:02}:{seconds:02}.{remainder:02}"


def subtitle(start, end, text):
    return f"Dialogue: 0,{timestamp(start)},{timestamp(end)},Dispatch,,0,0,0,,{text}"


def take_start(directory, expected):
    take = read_json(directory / "take.json")
    if (take["shot"], take["variant"], take["fps"]) != ("T1", 0, FPS):
        raise ValueError(f"Expected a T1 opening at {FPS} fps in {directory}.")
    start = int(take["start_frame"])
    for name, seconds in expected.items():
        markers = [marker["frame"] for marker in take["markers"] if marker.get("name") == name]
        if len(markers) != 1 or abs(markers[0] - start - seconds * FPS) > 2:
            raise ValueError(f"The T1 take in {directory} does not match the current timing for {name}.")
    return start


def cut_filters(index, first, last, name):
    samples = SAMPLE_RATE // FPS
    grade = ",curves=all='0/0 0.06/0.105 0.17/0.235 0.5/0.54 1/1'" if index == 0 else ""
    return [
        f"[{index}:v]{trim_video(first, last)}{grade},scale=out_range=tv,format=yuv420p[v{name}]",
        f"[{index}:a]{trim_audio(first * samples, last * samples)}[a{name}]",
    ]


def edit(encoder, args):
    inputs = movie_inputs([args.cab / "take.avi", args.exterior / "take.avi", args.narration / "02.wav",
                          args.narration / "03.wav", ROOT / "assets/audio/promo/memory_intro.wav"])
    timeline = shot_data("T1")["timeline"]
    exterior = take_cue(timeline, "name", "exterior_cut")["at"]
    briefing = take_cue(timeline, "name", "briefing_cut")["at"]
    line = next(cue["at"] for cue in timeline if cue.get("do") == "line" and cue.get("id") == 1)
    expected = {"exterior_cut": exterior, "briefing_cut": briefing, "line 1": line,
                "blink_closed": take_cue(timeline, "name", "blink_closed")["at"]}

    # Both views share a take clock so the RV keeps its place in the drive.
    cab_start = take_start(args.cab, expected)
    exterior_start = take_start(args.exterior, expected)
    exterior_frame, briefing_frame = round(exterior * FPS), round(briefing * FPS)
    end = round(take_cue(timeline, "do", "end")["at"] * FPS)
    args.output_directory.mkdir(parents=True, exist_ok=True)
    subtitles = [
        subtitle(line, line + 3.62, "This is Shelter Four dispatch."),
        subtitle(exterior, exterior + 3.33, "Unit 4712."),
        subtitle(exterior + 3.56, exterior + 7.52, "You are assigned to Route 9."),
        subtitle(exterior + 7.80, exterior + 10.86, "Proceed to relay station."),
        subtitle(briefing, briefing + 1.64, "Mission briefing."),
    ]
    (args.output_directory / "opening.ass").write_text(SUBTITLE_HEADER + "\n".join(subtitles) + "\n",
                                                       encoding="utf-8", newline="\n")

    filters = [
        *cut_filters(0, cab_start, cab_start + exterior_frame, "cab"),
        *cut_filters(1, exterior_start + exterior_frame, exterior_start + briefing_frame, "exterior"),
        *cut_filters(0, cab_start + briefing_frame, cab_start + end, "briefing"),
        f"[acab]afade=t=in:st=1:d=0.32,afade=t=out:st={exterior - 0.04:.2f}:d=0.04[cab]",
        f"[aexterior]volume=0.55,afade=t=in:d=0.04,afade=t=out:st={briefing - exterior - 0.04:.2f}:d=0.04[road]",
        "[2:a]highpass=f=320,lowpass=f=3150,aecho=1:0.82:30|63:0.12|0.04,volume=1.6,"
        "aresample=48000,aformat=channel_layouts=stereo[assignment]",
        "[road][assignment]amix=inputs=2:duration=first:normalize=0[exterior]",
        "[abriefing]afade=t=in:d=0.04,asplit[dry][muffled]",
        "[dry]volume='if(isnan(t),1,max(0,1-t/0.55))':eval=frame[near]",
        "[muffled]lowpass=f=430,volume='if(isnan(t),0,min(1,t/0.55))':eval=frame[far]",
        "[3:a]volume=1.4,aresample=48000,aformat=channel_layouts=stereo[briefing_voice]",
        "[4:a]volume=0.30,aformat=channel_layouts=stereo[memory]",
        "[near][far][briefing_voice][memory]amix=inputs=4:duration=first:normalize=0[briefing]",
        "[vcab][cab][vexterior][exterior][vbriefing][briefing]concat=n=3:v=1:a=1[picture][sound]",
        "[picture]ass=opening.ass[captioned]",
    ]
    encoded_movie(encoder, [*inputs, *complex_filters(filters, picture="[captioned]")],
                  args.output_directory, "promo-scenes-01-03-review.mp4")


def add_arguments(parser):
    parser.add_argument("--cab", required=True, type=Path)
    parser.add_argument("--exterior", required=True, type=Path)
    parser.add_argument("--narration", default=Path(".godot/promo/narration"), type=Path)


if __name__ == "__main__":
    sys.exit(run_edit(__doc__, "promo-opening", add_arguments, edit))
