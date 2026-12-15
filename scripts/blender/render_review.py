"""Matched preview renders for asset_audit.py --render-dir, using Blender's Python."""
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector


# Blender axes. Keep this order in the sheet and the audit.
VIEWS = {
    "front": (0, -1, 0), "side": (1, 0, 0), "back": (0, 1, 0),
    "oblique": (1, -1, 0.65), "top": (0, 0, 1), "underside": (0, 0, -1),
}
MODES = ("material", "clay")
PIXELS = 512


def studio(objects):
    """Freeze the current evaluated pose without importing the source camera, lights or compositor."""
    graph = bpy.context.evaluated_depsgraph_get()
    scene = bpy.data.scenes.new("Asset review")
    for source in objects:
        evaluated = source.evaluated_get(graph)
        mesh = bpy.data.meshes.new_from_object(evaluated, depsgraph=graph)
        for index, slot in enumerate(evaluated.material_slots):
            mesh.materials[index] = slot.material
        obj = bpy.data.objects.new(source.name, mesh)
        scene.collection.objects.link(obj)
        obj.matrix_world = evaluated.matrix_world

    scene.render.engine = "CYCLES"
    scene.cycles.samples = 8
    scene.cycles.use_denoising = True
    scene.render.resolution_x = scene.render.resolution_y = PIXELS
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.color = (0.35, 0.35, 0.35)
    for direction, energy in [((-3, -4, 5), 3.0), ((4, 3, 2), 2.0), ((1, -1, -4), 1.2)]:
        light = bpy.data.lights.new("Studio", "SUN")
        light.energy = energy
        light.angle = 0.18
        sun = bpy.data.objects.new("Studio", light)
        scene.collection.objects.link(sun)
        sun.rotation_euler = Vector(direction).to_track_quat("Z", "Y").to_euler()
    camera = bpy.data.objects.new("Review", bpy.data.cameras.new("Review"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    camera.data.type = "ORTHO"
    return scene


def inspect_frame(pixels):
    """Detect unusable captures independently of object color and lighting."""
    mask = pixels[:, :, 3] > 0.02
    if not mask.any():
        return "empty"
    if mask[[0, -1], :].any() or mask[:, [0, -1]].any():
        return "touches frame edge"
    return None


def render_review(objects, report, output: Path):
    if not report.get("triangles"):
        raise ValueError("Cannot render an empty mesh selection")
    output.mkdir(parents=True, exist_ok=False)
    scene = studio(objects)
    camera = scene.camera
    lo, hi = Vector(report["bounds_min"]), Vector(report["bounds_max"])
    center = (lo + hi) / 2
    diameter = (hi - lo).length
    camera.data.clip_start = diameter * 0.001
    camera.data.clip_end = diameter * 5
    clay = bpy.data.materials.new("Review clay")
    clay.diffuse_color = (0.38, 0.38, 0.38, 1)
    clay.roughness = 0.9
    sheet = np.ones((4 * PIXELS, 3 * PIXELS, 4), dtype=np.float32)
    frames = []
    for row, mode in enumerate(MODES):
        if mode == "clay":
            scene.view_layers[0].material_override = clay
        for index, (view, direction) in enumerate(VIEWS.items()):
            axis = Vector(direction).normalized()
            camera.location = center + axis * (2 * diameter)
            rotation = axis.to_track_quat("Z", "Y")
            camera.rotation_euler = rotation.to_euler()
            # Project the world bounding box on the camera's right and up axes.
            axes = rotation.to_matrix().transposed()
            spans = [Vector(map(abs, axes[i])).dot(hi - lo) for i in (0, 1)]
            camera.data.ortho_scale = max(*spans, diameter * 0.1) * 1.12
            path = output / f"{mode}-{view}.png"
            scene.render.filepath = str(path)
            bpy.ops.render.render(scene=scene.name, write_still=True)
            image = bpy.data.images.load(str(path), check_existing=False)
            pixels = np.empty((PIXELS, PIXELS, 4), dtype=np.float32)
            image.pixels.foreach_get(pixels.ravel())
            bpy.data.images.remove(image)
            issue = inspect_frame(pixels)
            if issue:
                report["issues"].append(f"{path.name}: {issue}")
            frames.append(path.name)
            # Blender pixel buffers start at the bottom. Pair each material row with its clay row.
            y = (3 - 2 * (index // 3) - row) * PIXELS
            x = index % 3 * PIXELS
            alpha = pixels[:, :, 3:]
            sheet[y:y + PIXELS, x:x + PIXELS, :3] = pixels[:, :, :3] * alpha + (0.27, 0.29, 0.32) * (1 - alpha)
    preview = bpy.data.images.new("Review sheet", width=sheet.shape[1], height=sheet.shape[0])
    preview.pixels.foreach_set(sheet.ravel())
    preview.file_format = "PNG"
    preview.filepath_raw = str(output / "sheet.png")
    preview.save()
    print(f"REVIEW {preview.filepath_raw}")
    return {"state": "needs_visual_review", "sheet": "sheet.png", "frames": frames}
