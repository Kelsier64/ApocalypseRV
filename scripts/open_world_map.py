# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow==11.3.0"]
# ///
"""Render seven by seven preview regions with independent terrain and access panels."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw, ImageFont

from agent.tooling import ROOT, godot_console, require_tool

INK = "#172e37"
PAPER = "#f5f3eb"


def font(size, bold=False):
    for name in (("segoeuib.ttf", "DejaVuSans-Bold.ttf") if bold else ("segoeui.ttf", "DejaVuSans.ttf")):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default(size=size)


ACCESS = ("#3d574e", "#afbf9d", "#e0bf85")
WATER = "#206693"
RELAY = "#9e2e28"


def relief(data):
    rows = data["samples"]
    n = len(rows)
    step = data["span"] / n
    pixels = bytearray()
    for j, line in enumerate(rows):
        up, down = rows[max(j - 1, 0)], rows[min(j + 1, n - 1)]
        for i in range(0, len(line), 3):
            y, rgb, wet = line[i:i + 3]
            if wet:
                pixels.extend((34, 90, 132) if wet > data["ford_cm"] else (51, 143, 175))
                continue
            dx = line[min(i + 3, len(line) - 3)] - line[max(0, i - 3)]
            dz = down[i] - up[i]
            light = max(-60, min(53, round((dx + dz) * 6 / step)))
            if y // 100 != up[i] // 100 or y // 100 != line[max(0, i-3)] // 100:
                light -= 11
            for shift in (16, 8, 0):
                pixels.append(max(0, min(255, ((rgb >> shift) & 255) + light)))
    return Image.frombytes("RGB", (n, n), bytes(pixels))


def render(data, path):
    n = len(data["samples"])
    scale = n / data["span"]
    left, top, gap = 72, 174, 86
    right = left + n + gap
    image = Image.new("RGB", (right + n + 52, top + n + 169), PAPER)
    draw = ImageDraw.Draw(image)
    start_x, start_z = data["start"]

    def label(x, y, text, size=18, color=INK, bold=False, anchor="la"):
        draw.text((x, y), text, fill=color, font=font(size, bold), anchor=anchor)

    label(left, 26, "Open terrain", 42, bold=True)
    label(right + n, 40, f"SEED  {data['seed']}     /     {data['span']/1000:g} × {data['span']/1000:g} km     /     NORTH  ↑", 22, bold=True, anchor="ra")
    draw.line((left, 96, right+n, 96), fill=INK, width=2)
    label(left, 110, "01    Relief and water", 26, bold=True)
    label(right, 110, "02    Road permissions and routes", 26, bold=True)
    image.paste(relief(data), (left, top))
    # Tile lines are aligned to world zero. Region edges can fall between them.
    grid = ImageDraw.Draw(image, "RGBA")
    for axis, offset in enumerate((start_x, start_z)):
        for tile in range(math.ceil(offset / data["chunk"]), math.ceil((offset + data["span"]) / data["chunk"])):
            pixel = round((tile * data["chunk"] - offset) * scale)
            line = (left, top+pixel, left+n, top+pixel) if axis else (left+pixel, top, left+pixel, top+n)
            grid.line(line, fill=(35, 48, 43, 23))
    cell = n // 7
    for i, row in enumerate(data["regions"]):
        x, y = right + i % 7 * cell, top + i // 7 * cell
        draw.rectangle((x, y, x+cell-1, y+cell-1), fill=ACCESS[row["access"]])
        label(x + 8, y + 7, data["names"][row["kind"]].title(), 16,
              PAPER if row["access"] == 0 else INK, True)
    for origin in (left, right):
        for i in range(8):
            x, y = origin + i * cell, top + i * cell
            shade = "#59695e" if origin == left else PAPER
            draw.line((x, top, x, top+n), fill=shade)
            draw.line((origin, y, origin+n, y), fill=shade)
            label(x, top-17, f"{(start_x + i * data['region'])/1000:g}", 15, anchor="mm")
            label(origin - 9, y, f"{(start_z + i * data['region'])/1000:g}", 15, anchor="rm")
        draw.rectangle((origin, top, origin+n, top+n), outline=INK, width=2)

        def project(point):
            return round(origin + (point[0]-start_x)*scale), round(top + (point[1]-start_z)*scale)

        def dot(at, radius, color):
            x, y = at
            draw.ellipse((x-radius, y-radius, x+radius, y+radius), fill=color, outline=INK, width=2)

        for road in data["roads"]:
            points = [project(point) for point in road["points"]]
            width = (4, 3, 2)[road["kind"]]
            draw.line(points, fill="#262a26", width=width+2, joint="curve")
            draw.line(points, fill=("#ffce59", "#f5f0d6", "#cd8657")[road["kind"]], width=width, joint="curve")
        for row in data["regions"]:
            if row["col"] == row["row"] == 0:
                x, y = project((0, 0))
                draw.regular_polygon((x, y, 12), 4, fill="#fefbf3", outline=INK, width=2)
                label(x, y-1, "S", 14, bold=True, anchor="mm")
        for site in data["sites"]:
            if site["access"] == "FIXED":
                continue
            x, y = project(site["root"])
            if site["role"] == "ANCHOR":
                dot((x, y), 8, RELAY)
                continue
            color = {"SUPPLY": "#ffb029", "DEEP": "#ac83ef", "SCAVENGE": PAPER}[site["role"]]
            if site["access"] == "WILD":
                draw.regular_polygon((x, y, 7), 3, fill=color, outline=INK, width=2)
            else:
                dot((x, y), 5, color)
    baseline = top+n+28
    counts = Counter(region["access"] for region in data["regions"])
    for i, name in enumerate(data["names"] + ["water"]):
        x = left + i*120
        draw.rectangle((x, baseline, x+20, baseline+20), fill=WATER if i == 6 else data["colors"][i])
        label(x+27, baseline-2, name.title(), 17)
    for i, name in enumerate(["No roads", "Local only", "Trunk allowed"]):
        x = right + i*262
        draw.rectangle((x, baseline, x+20, baseline+20), fill=ACCESS[i])
        label(x+32, baseline-3, f"{name}  ·  {counts[i]}", 18, bold=True)
    label(left, baseline+44, f"X and Z in km   /   {data['region']} m regions   /   {data['chunk']:g} m tiles   /   10 m contours", 18)
    label(left, baseline+82, "S   Opening shelter", 18, bold=True)
    label(left+220, baseline+82, "Red   Relay", 18, RELAY, True)
    label(left+420, baseline+82, "Gold trunk   /   White county   /   Brown dirt", 18, bold=True)
    count = sum("station" in region for region in data["regions"])
    label(right, baseline+44, f"{count} relays   /   One per {data['group']} × {data['group']} regions   /   {data['wilderness']:.0%} wilderness roll in eligible regions", 18)
    label(right, baseline+82, f"{len(data['sites'])} sites    /    Gold  Fuel     Purple  Bunker     White  Scavenge     ▲  Wild", 18)
    image.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("seed", type=int)
    parser.add_argument("--size", type=int)
    parser.add_argument("--group", type=int)
    parser.add_argument("--wilderness", type=float)
    parser.add_argument("--center", type=int, nargs=2, default=(0, 0), metavar=("COL", "ROW"))
    parser.add_argument("--density", type=float, nargs=2, metavar=("CONNECTED", "WILD"),
                        help="Target sites per square kilometre, excluding anchors")
    parser.add_argument("--godot")
    args = parser.parse_args()
    if ((args.size is not None and not 1200 <= args.size <= 3000)
            or (args.group is not None and not 2 <= args.group <= 5)
            or (args.wilderness is not None and not 0 <= args.wilderness <= 1)):
        parser.error("Use size 1200–3000, group 2–5 and wilderness 0–1")
    engine = godot_console(require_tool("godot", override=args.godot))
    # Let the engine resolve omitted settings from the same profile as the driving preview.
    settings = [args.seed, args.size, args.group, args.wilderness, *args.center]
    params = ["default" if value is None else str(value) for value in settings]
    output = ROOT / ".godot"
    output.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=output) as folder:
        sample = Path(folder) / "atlas.json"
        subprocess.run([engine, "--headless", "--path", str(ROOT), "--script", "res://scripts/open_world_map.gd",
                        "--", *params, str(sample), *map(str, args.density or ["default", "default"])], cwd=ROOT, check=True, timeout=180)
        atlas = json.loads(sample.read_text(encoding="utf-8"))
        resolved = [atlas["seed"], atlas["region"], atlas["group"], atlas["wilderness"], *args.center]
        if args.density:
            resolved.extend(args.density)
        data = output / ("open-world-" + "-".join(map(str, resolved)) + ".json")
        sample.replace(data)
        (sample.parent / "atlas-soil.png").replace(data.with_name(data.stem + "-soil.png"))
    render(atlas, data.with_suffix(".png"))
    print(data.with_suffix(".png"))


if __name__ == "__main__":
    main()
