# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow==11.3.0"]
# ///
"""Render the v20 planning atlas. Run from any directory after Godot import."""
import argparse
from collections import Counter
import math
import json
import subprocess

from PIL import Image, ImageChops, ImageColor, ImageDraw, ImageFont

from agent.tooling import ROOT, godot_console, require_tool

COLORS = ["#b8c591", "#aaa6a3", "#78aaa3", "#aca0be", "#cb9c79", "#759375"]
POOLS = {"stop": ("Major stop", "#ac263a"), "mile_end": ("Fuel infill", "#ffb900"),
         "minor": ("Minor roadside", "#f4edce"), "offroad": ("Off-road", "#513481"),
         "megashelter": ("Megashelter pool", "#ef781e")}
INK = "#172e37"
PAPER = "#f5f3eb"
WIDTH = 1500
PLOT = 1360
LEFT = 88


def font(size, bold=False):
    for name in (("segoeuib.ttf", "DejaVuSans-Bold.ttf") if bold else ("segoeui.ttf", "DejaVuSans.ttf")):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default(size=size)


def terrain(image, draw, data, route, xy):
    for a, b in zip(route, route[1:]):
        left, right = xy(a["s"], 0)[0], xy(b["s"], 0)[0]
        color = ImageColor.getrgb(COLORS[a["form"]])
        next_color = ImageColor.getrgb(COLORS[a["next"]])
        mixed = tuple(round(v + (w - v) * a["blend"]) for v, w in zip(color, next_color))
        draw.rectangle((left, 0, right, image.height - 1), fill=mixed)
        if a["valley"] > 0:
            center = xy(a["s"], a["x"])[1]
            half = max(2, int(image.height * .10 * a["valley"]))
            draw.rectangle((left, center - half, right, center + half), fill="#986c49")


def relief(image, draw, data, route, xy):
    shade = Image.new("L", image.size, 128)
    relief_draw = ImageDraw.Draw(shade)
    survey = data["relief"]
    for a, b in zip(survey, survey[1:]):
        u = xy(a["s"], 0)[0]
        v = xy(b["s"], 0)[0]
        if v < 0 or u >= image.width:
            continue
        for i in range(1, len(a["h"]) - 1):
            lateral = -data["half_width"] + (i-1) * 25
            cross = (a["h"][i+1] - a["h"][i-1]) / 50
            along = (b["h"][i] - a["h"][i]) / (b["s"] - a["s"])
            light = 128 + round(max(-30, min(30, (cross - along) * 43)))
            relief_draw.rectangle((u, xy(0, lateral-12.5)[1], v, xy(0, lateral+12.5)[1]), fill=light)
    image.paste(ImageChops.add(image, shade.convert("RGB"), offset=-128))


def rivers(image, draw, data, route, xy):
    for river in data["rivers"]:
        banks = river["banks"]
        polygon = [xy(lo, x) for x, lo, hi in banks] + [xy(hi, x) for x, lo, hi in reversed(banks)]
        draw.polygon(polygon, fill="#377da1")


def road(image, draw, data, route, xy):
    for outline in (True, False):
        for a, b in zip(route, route[1:]):
            segment = [xy(a["s"], a["x"]), xy(b["s"], b["x"])]
            width = max(3, round(a["width"] * image.height / (2 * data["half_width"])))
            color = INK if outline else ("#f9e29b" if a["deck"] else "#47555a")
            draw.line(segment, fill=color, width=width + 2 if outline else width)


def sites(image, draw, data, route, xy):
    for site in data["sites"]:
        x, y = xy(site["s"], site["x"])
        color = POOLS[site["pool"]][1]
        draw.ellipse((x-5, y-5, x+5, y+5), fill=color, outline=INK, width=2)


def chunks(image, draw, data, route, xy):
    length = data["chunk_length"]
    first = math.ceil(route[0]["s"] / length)
    last = math.floor(route[-1]["s"] / length)
    for row in range(first, last + 1):
        x, _ = xy(row * length, 0)
        for y in range(0, image.height, 8):
            draw.line((x, y, x, y + 3), fill="#516969")


LAYERS = [terrain, relief, chunks, rivers, road, sites]


def render(data, path):
    start, end = data["start"], data["end"]
    span = end - start
    strip = min(span, max(3000, math.ceil(span / 4 / 500) * 500))
    rows = math.ceil(span / strip)
    half = data["half_width"]
    height = min(430, max(160, round(2 * half * PLOT / strip)))
    row_height = height + 80
    canvas = Image.new("RGB", (WIDTH, 217 + rows * row_height + 26), PAPER)
    d = ImageDraw.Draw(canvas)
    d.text((LEFT, 16), "World generation   /   Route atlas", fill=INK, font=font(38, True))
    d.text((LEFT, 69), f'Seed {data["seed"]}    ·    Generation {data["version"]}    ·    {start/1000:g} to {end/1000:g} km    ·    {len(data["sites"])} sites', fill=INK, font=font(23))
    d.text((LEFT, 113), "Landform / tree density", fill=INK, font=font(18, True))
    for i, kind in enumerate(data["kinds"]):
        x = LEFT + 225 + i * 169
        d.rectangle((x, 117, x+24, 130), fill=COLORS[i])
        d.text((x+32, 109), f"{kind.title()} {data['tree_density'][i]:g}", fill=INK, font=font(18))
    x = LEFT
    for name, color in [("Road", "#47555a"), ("Deck", "#f9e29b"), ("River", "#377da1"), ("Dry valley", "#986c49")]:
        d.line((x, 162, x+22, 162), fill=color, width=7)
        d.text((x+29, 149), name, fill=INK, font=font(17))
        x += 131
    for name, color in POOLS.values():
        d.ellipse((x, 155, x+12, 167), fill=color, outline=INK)
        d.text((x+18, 149), name, fill=INK, font=font(17))
        x += round(d.textlength(name, font=font(17))) + 41
    d.text((LEFT, 184), "Horizontal axis: station (-world Z), km     /     Vertical axis: world X, m     /     Dashed lines mark chunk boundaries", fill=INK, font=font(16))
    low = math.floor(min(p["y"] for p in data["route"]))
    high = max(low + 1, math.ceil(max(p["y"] for p in data["route"])))
    for row in range(rows):
        lo = start + row * strip
        hi = min(end, lo + strip)
        top = 244 + row * row_height
        panel_width = max(1, round((hi-lo)/strip*PLOT))
        panel = Image.new("RGB", (panel_width, height), PAPER)
        draw = ImageDraw.Draw(panel)

        def xy(station, lateral):
            return round((station - lo) * PLOT / strip), round((lateral + half) * (height-1)/(half*2))

        route = [a for a in data["route"] if lo-5 <= a["s"] <= hi+5]
        for layer in LAYERS:
            layer(panel, draw, data, route, xy)
        canvas.paste(panel, (LEFT, top))
        d.rectangle((LEFT, top, LEFT+panel_width-1, top+height-1), outline=INK)
        step = max(1, round(strip / 6))
        for s in range(lo, hi, step):
            x = LEFT + xy(s, 0)[0]
            d.text((x, top-24), f"{s/1000:g}", fill=INK, font=font(16))
        d.text((LEFT+panel_width, top+height+2), f"{hi/1000:g} km", fill=INK, font=font(15), anchor="rt")
        for value in (-half, 0, half):
            d.text((LEFT-7, top+xy(lo, value)[1]), f"{value:+g}", fill=INK, font=font(15), anchor="rm")
        base = top + height + 45
        elevation = [(LEFT + xy(p["s"], 0)[0], base - 27 * (p["y"] - low) / (high - low))
                     for p in route if lo <= p["s"] <= hi]
        d.line((LEFT, base, LEFT+panel_width, base), fill="#bfc2b7")
        if len(elevation) > 1:
            d.line(elevation, fill=INK, width=2)
        d.text((LEFT-7, base-16), "Road Y", fill=INK, font=font(13), anchor="rm")
        d.text((LEFT-7, base), f"{low} to {high} m", fill=INK, font=font(12), anchor="rm")
    canvas.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("seed", type=int)
    parser.add_argument("start", type=int)
    parser.add_argument("end", type=int)
    parser.add_argument("--godot")
    args = parser.parse_args()
    if args.end <= args.start:
        parser.error("end must exceed start")
    try:
        engine = godot_console(require_tool("godot", override=args.godot))
    except ValueError as error:
        parser.error(str(error))
    base = ROOT / ".godot" / f"worldgen-map-{args.seed}-{args.start}-{args.end}"
    subprocess.run([engine, "--headless", "--path", str(ROOT), "--log-file", str(base.with_suffix(".log")),
                    "--script", "res://scripts/worldgen_map.gd", "--", str(args.seed), str(args.start), str(args.end)],
                   cwd=ROOT, check=True)
    data = json.loads(base.with_suffix(".json").read_text(encoding="utf-8"))
    render(data, base.with_suffix(".png"))
    print(base.with_suffix(".png"), dict(Counter(s["pool"] for s in data["sites"])))


if __name__ == "__main__":
    main()
