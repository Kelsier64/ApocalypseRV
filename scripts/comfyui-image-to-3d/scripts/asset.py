# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Turn queued reference images into game props with local ComfyUI TRELLIS.2.

  check [asset ...]    validate the queue and references, print prompts for missing ones, draw one sheet
  make asset ...       generate, fit, reduce and render one review sheet per asset; safe to repeat
  publish asset ...    after review: deliver the model, icon and README, swap the scene, drop the queue entry

The queue is art_source/image_to_3d.toml. Work files stay in .godot/art-work/<asset>/.
Exit codes: 0 done, 1 something stopped (see "error")."""
import argparse
import json
import re
import shutil
import subprocess
import sys
import tomllib
from io import BytesIO
from pathlib import Path
from types import SimpleNamespace

from PIL import Image, ImageDraw, ImageFont

import generate
import prepare_prop as prop
import review

ROOT = Path(__file__).resolve().parents[3]
QUEUE = "art_source/image_to_3d.toml"
ICONS = "core/inventory_item_icons.gd"
TEXTURE_LIMIT = 512
FIELDS = {"scene", "size", "triangles", "look", "origin", "offset", "rotation_y", "method"}
require = prop.require


def load_queue(repo):
    """Return the shared style text and the validated entries."""
    data = tomllib.loads((repo / QUEUE).read_text(encoding="utf-8"))
    style = data.pop("style").strip()
    for name, entry in data.items():
        where = f"{QUEUE} [{name}]: "
        require(re.fullmatch(r"[a-z][a-z0-9_]*", name) and isinstance(entry, dict), where + "invalid asset name")
        require({"scene", "size", "triangles", "look"} <= set(entry) <= FIELDS, where + "missing or unknown field")
        entry.setdefault("origin", "center")
        entry.setdefault("offset", [0, 0, 0])
        entry.setdefault("rotation_y", 0)
        entry.setdefault("method", "image")
        require(entry["method"] in ("image", "blender"), where + 'method must be "image" or "blender"')
        require((repo / entry["scene"]).is_file(), where + "scene not found")
        require(len(entry["size"]) == 3 and min(entry["size"]) > 0 and len(entry["offset"]) == 3, where + "size and offset need X, Y, Z in metres")
        require(entry["origin"] in ("center", "bottom-center"), where + "invalid origin")
        require(100 <= entry["triangles"] <= 50000, where + "triangles must be 100-50000")
        if entry["method"] == "image":
            prop.wrapper_bytes((repo / entry["scene"]).read_bytes(), name, entry["offset"])
    return style, data


def select(entries, names):
    unknown = sorted(set(names) - set(entries))
    require(not unknown, "Not in the queue: " + ", ".join(unknown))
    manual = [name for name in names if entries[name]["method"] == "blender"]
    require(not manual, "Build in Blender and remove the entry by hand: " + ", ".join(manual))
    return list(dict.fromkeys(names))


def work(repo, name):
    return repo / ".godot/art-work" / name


def reference_path(repo, name):
    draft = work(repo, name) / "reference.png"
    return draft if draft.is_file() else repo / "art_source" / name / "reference.png"


def check_reference(path):
    """Reject what TRELLIS would turn into stray geometry; return the decoded image."""
    data, _ = generate.reference(path)
    image = Image.open(BytesIO(data)).convert("RGBA")
    alpha = image.getchannel("A")
    left, top, right, bottom = alpha.point(lambda a: 255 if a > 16 else 0).getbbox() or (0, 0, 0, 0)
    require(left > 0 and top > 0 and right < image.width and bottom < image.height,
            "The object, a shadow or a background touches the image edge")
    return image


def label_sheet(cells, columns, cell, path):
    """Save labelled images as one grid."""
    rows = -(-len(cells) // columns)
    sheet = Image.new("RGB", (columns * cell, rows * (cell + 28)), (38, 40, 44))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(size=18)
    for index, (label, image) in enumerate(cells):
        x, y = index % columns * cell, index // columns * (cell + 28)
        image = image.convert("RGBA")
        image.thumbnail((cell, cell))
        backing = Image.new("RGBA", image.size, (96, 98, 102, 255))
        backing.alpha_composite(image)
        sheet.paste(backing.convert("RGB"), (x + (cell - image.width) // 2, y + 28 + (cell - image.height) // 2))
        draw.text((x + 8, y + 4), label, fill=(235, 235, 235), font=font)
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)


def check(repo, style, entries, names):
    result, cells = {"ready": [], "missing": {}, "rejected": {}}, []
    for name in names:
        path = reference_path(repo, name)
        if not path.is_file():
            result["missing"][name] = {"save_as": (work(repo, name) / "reference.png").relative_to(repo).as_posix(),
                                       "prompt": entries[name]["look"].strip() + "\n\n" + style}
            continue
        try:
            cells.append((name, check_reference(path)))
            result["ready"].append(name)
        except (ValueError, OSError) as error:
            result["rejected"][name] = str(error)
    if cells:
        sheet = repo / ".godot/art-work/references.png"
        label_sheet(cells, 4, 420, sheet)
        result["sheet"] = str(sheet)
    return result


def numbered(folder, prefix):
    return sorted(folder.glob(prefix + "-[0-9][0-9]")) if folder.is_dir() else []


def following(folder, prefix):
    existing = numbered(folder, prefix)
    return folder / f"{prefix}-{int(existing[-1].name[-2:]) + 1 if existing else 1:02d}"


def generation_folder(repo, name, digest, fresh):
    """Resume the newest run made from this reference; otherwise name a new one."""
    folder = work(repo, name)
    for run in [] if fresh else reversed(numbered(folder, "run")):
        job = run / "generation/job.json"
        if job.is_file():
            saved = generate.read(job)
            if saved["reference_sha256"] == digest and saved["state"] not in ("PREPARING", "NOT_SUBMITTED"):
                return run / "generation"
    return following(folder, "run") / "generation"


def recover(folder):
    """Find a job whose POST reply was lost by its client ID, instead of submitting it twice."""
    job = generate.read(folder / "job.json")
    client = generate.Client(backend=job["backend"])
    queue = client.get("/queue")
    prompts = queue["queue_running"] + queue["queue_pending"]
    prompts += [record["prompt"] for record in client.get("/history?max_items=100").values()]
    found = [item[1] for item in prompts if len(item) > 3 and item[3].get("client_id") == job["client_id"]]
    require(len(found) == 1, "Submission state unknown and no matching ComfyUI job; look at ComfyUI, then pass --fresh")
    generate.reconcile(folder, found[0])


def generated(repo, name, backend, fresh, timeout):
    reference = reference_path(repo, name)
    require(reference.is_file(), "No reference image; run check for its prompt")
    check_reference(reference)
    folder = generation_folder(repo, name, prop.sha(reference.read_bytes()), fresh)
    if (folder / "raw.glb").is_file():
        return folder
    if not folder.exists():
        generate.submit(generate.Client(backend=backend), reference, folder, name)
    elif not generate.read(folder / "job.json").get("prompt_id"):
        recover(folder)
    state = generate.wait(folder, timeout)["state"]
    require(state != "UNKNOWN", "ComfyUI no longer knows this job (restarted?); pass --fresh to generate again")
    require(state == "ART_REVIEW_REQUIRED", "Still generating; run the same command again to resume")
    return folder


def shrink_textures(source, dest, limit=TEXTURE_LIMIT):
    doc, binary, _ = prop.decode(source)
    images = {}
    for entry, data in zip(doc["images"], prop.image_bytes(doc, binary)):
        with Image.open(BytesIO(data)) as image:
            if max(image.size) > limit:
                image.thumbnail((limit, limit), Image.Resampling.LANCZOS)
                stream = BytesIO()
                image.save(stream, format="PNG")
                data = stream.getvalue()
        images[entry["bufferView"]] = data
    require(not any(a["bufferView"] in images for a in doc["accessors"]), "Shared image/geometry view unsupported")
    packed = bytearray()
    for index, view in enumerate(doc["bufferViews"]):
        start = view.get("byteOffset", 0)
        data = images.get(index, bytes(binary[start:start + view["byteLength"]]))
        packed.extend(b"\0" * (-len(packed) % 4))
        view.update(byteOffset=len(packed), byteLength=len(data))
        packed.extend(data)
    dest.write_bytes(prop.encode(doc, packed))


def fit(repo, name, entry, source, run, rotation, reference):
    """Shrink, fit and reduce one GLB, then render its sheet and icon."""
    output = following(run, "fit")
    output.mkdir(parents=True)
    small = source.parent / "textured-512.glb" if source.name == "raw.glb" else output / "source.glb"
    shrink_textures(source, small)
    doc, binary, _ = prop.decode(small)
    triangles = len(prop.accessor(doc, binary, prop.supported(doc, binary)["indices"])) // 3
    ratio = entry["triangles"] / triangles
    params = prop.prepare(SimpleNamespace(source=small, output=output / "prepared", asset=name, size=entry["size"],
                                          origin=entry["origin"], rotation_y=rotation, front="+Z", gltfpack=None,
                                          ratio=ratio if ratio < 1 else None, error=0.025))
    review.run(SimpleNamespace(source=output / "prepared/final.glb", candidate=None, output=output / "review", godot=None, pose=None))
    views = output / "review/source"
    cells = [("reference", Image.open(reference))]
    cells += [("front +Z" if v == "front" else v, Image.open(views / "textured" / (v + ".png"))) for v in review.VIEWS]
    cells += [("icon", Image.open(views / "icon.png"))]
    cells += [("clay " + v, Image.open(views / "clay" / (v + ".png"))) for v in review.VIEWS]
    label_sheet(cells, 7, 360, output / "review.png")
    scale = params["fit_scale_xyz"]
    return {"asset": name, "sheet": str(output / "review.png"), "triangles": params["triangles"], "budget": entry["triangles"],
            "rotation_y": rotation, "axis_stretch": round(max(scale) / min(scale), 2)}


def make(repo, entries, names, args):
    failed = False
    for name in names:
        entry = entries[name]
        rotation = entry["rotation_y"] if args.rotation_y is None else args.rotation_y
        reference = reference_path(repo, name)
        folder = None
        try:
            folder = generated(repo, name, args.backend, args.fresh, args.timeout)
            source = Path(args.source).resolve() if args.source else folder / "raw.glb"
            print(json.dumps(fit(repo, name, entry, source, folder.parent, rotation, reference)), flush=True)
        except Exception as error:
            failed = True
            print(json.dumps({"asset": name, "error": str(error)}, ensure_ascii=False), flush=True)
            if folder is None:
                break  # Leave the shared queue alone until this job is understood.
    return failed


def without_entry(text, name):
    return re.sub(rf"(?ms)^\[{re.escape(name)}\]\n.*?(?=^\[|\Z)", "", text, count=1)


def readme(name, entry, params, note):
    title = name.replace("_", " ").title()
    size = " × ".join(f"{v:g}" for v in params["size_m"])
    job = params.get("generation", {})
    return f"""# {title}

The [scene](../../{entry['scene']}) uses the {size} m [runtime model](../../assets/models/{name}/{name}.glb), origin {params['origin']}, front +Z.

The [reference](reference.png) was generated from this description: {' '.join(entry['look'].split())}

TRELLIS.2 ran the pinned 1024 single-image profile with seed {job.get('seed', 'unknown')} and prompt ID `{job.get('prompt_id', 'unknown')}`. The mesh was rotated {params['rotation_y_degrees']:g} degrees and reduced from {params['raw_triangles']:,} to {params['triangles']:,} triangles, with textures up to {TEXTURE_LIMIT} px. The editable mesh is in `editable/`; [model parameters](model_parameters.json) hold the fit and hashes.

Known issues: {note}
"""


def publish(repo, entries, names, note):
    touched = [QUEUE]
    for name in names:
        entry = entries[name]
        fits = [f for run in numbered(work(repo, name), "run") for f in numbered(run, "fit") if (f / "review.png").is_file()]
        require(fits, name + ": nothing to publish; run make first")
        latest = max(fits, key=lambda f: (f / "review.png").stat().st_mtime)
        reference = reference_path(repo, name)
        job = latest.parent / "generation/job.json"
        require(generate.read(job)["reference_sha256"] == prop.sha(reference.read_bytes()),
                name + ": the reference changed after the last make; run make again")
        params = prop.publish(latest / "prepared", entry["scene"], repo, entry["offset"])
        source = repo / "art_source" / name
        if reference != source / "reference.png":
            shutil.copyfile(reference, source / "reference.png")
        (source / "README.md").write_text(readme(name, entry, params, note), encoding="utf-8", newline="\n")
        icon = re.search(rf'"res://{re.escape(entry["scene"])}": preload\("res://([^"]+\.png)"\)', (repo / ICONS).read_text(encoding="utf-8"))
        if icon:
            shutil.copyfile(latest / "review/source/icon.png", repo / icon[1])
            touched.append(icon[1])
        queue = repo / QUEUE
        queue.write_text(without_entry(queue.read_text(encoding="utf-8"), name).rstrip() + "\n", encoding="utf-8", newline="\n")
        touched += [entry["scene"], f"assets/models/{name}", f"art_source/{name}"]
    return touched


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("check").add_argument("assets", nargs="*", help="default: the whole queue")
    command = commands.add_parser("make")
    command.add_argument("assets", nargs="+")
    command.add_argument("--rotation-y", type=float, help="degrees that turn the model's front to +Z; reuses the generated mesh")
    command.add_argument("--source", help="fit this repaired GLB instead of the generated mesh (one asset)")
    command.add_argument("--fresh", action="store_true", help="generate again even though this reference already has a run")
    command.add_argument("--backend", default="http://127.0.0.1:8188")
    command.add_argument("--timeout", type=float, default=1800, help="seconds to wait for each generation")
    command = commands.add_parser("publish")
    command.add_argument("assets", nargs="+")
    command.add_argument("--note", default="none seen in review.", help="known issues for the README")
    args = parser.parse_args()
    try:
        style, entries = load_queue(ROOT)
        names = select(entries, args.assets or [name for name in entries if entries[name]["method"] == "image"])
        if args.action == "check":
            blender = [name for name in entries if entries[name]["method"] == "blender"]
            print(json.dumps({**check(ROOT, style, entries, names), "blender": blender}, indent=2, ensure_ascii=False))
        elif args.action == "make":
            require(len(names) == 1 or (args.source is None and args.rotation_y is None), "--source and --rotation-y take one asset")
            return int(make(ROOT, entries, names, args))
        else:
            touched = publish(ROOT, entries, names, args.note)
            subprocess.run([review.require_tool("godot"), "--headless", "--path", str(ROOT), "--import"],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900)
            print(json.dumps({"published": names, "stage": touched}, indent=2))
    except Exception as error:
        print(json.dumps({"error": str(error)}, ensure_ascii=False))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
