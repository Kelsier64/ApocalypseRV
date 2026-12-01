"""Run in Blender with the original v020 export scene open (see the asset README)."""
import json
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector
from mathutils.kdtree import KDTree

ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets/models"
VEC3 = struct.Struct("<3f")


def gltf_point(point):
    return Vector((point.x, point.z, -point.y))


def shape_thumbs(body):
    mesh = body.data
    # Six corners per authored cross-section in the accepted v020 export mesh.
    rings = [[mesh.vertices[i].co.copy() for i in range(start, start + 6)]
             for start in (3392, 3398, 3404, 3410)]
    centers = [sum(ring, Vector()) / len(ring) for ring in rings]
    axis = (centers[-1] - centers[1]).normalized()
    plane = (rings[1][1] - rings[1][0]).cross(rings[1][3] - rings[1][0]).normalized()
    if plane.dot(axis) < 0:
        plane.negate()
    stations = [point.dot(plane) for point in centers]
    align = plane.rotation_difference(axis)
    # Keep the web of the thumb attached. Square up the pad over the last
    # phalanx and narrow the terminal face so it reads as a rounded glove.
    turns = (0.0, 0.34, 0.86, 1.0)
    scales = (1.0, 1.0, 1.02, 0.58)
    pad_centers = list(centers)
    pad_centers[2] = centers[1].lerp(centers[3], 0.54)
    original = [(v.co.copy(), v.normal.copy()) for v in mesh.vertices]
    groups = {g.index for g in body.vertex_groups if g.name.startswith("thumb_")}
    counts = {"R": 0, "L": 0}
    for vertex in mesh.vertices:
        if not any(g.group in groups and g.weight > 0.001 for g in vertex.groups):
            continue
        sign = 1 if vertex.co.x < 0 else -1
        point = vertex.co.copy()
        point.x *= sign
        station = point.dot(plane)
        if station <= stations[0] + 0.00001:
            continue
        span = next((i for i in range(3) if station <= stations[i+1]), 2)
        t = max(0.0, min(1.0, (station - stations[span]) / (stations[span+1] - stations[span])))
        center = centers[span].lerp(centers[span+1], t)
        angle = turns[span] + (turns[span+1] - turns[span]) * t
        radius = scales[span] + (scales[span+1] - scales[span]) * t
        point = pad_centers[span].lerp(pad_centers[span+1], t) + Quaternion().slerp(align, angle) @ ((point - center) * radius)
        point.x *= sign
        vertex.co = point
        counts["R" if sign > 0 else "L"] += 1
    assert counts["R"] == counts["L"] and counts["R"] > 20, counts
    mesh.update()
    changes = {}
    for vertex, (old, normal) in zip(mesh.vertices, original):
        if (vertex.co - old).length < 1e-6 and normal.dot(vertex.normal) > 0.999999:
            continue
        changes[tuple(gltf_point(old))] = (gltf_point(vertex.co), gltf_point(normal).rotation_difference(gltf_point(vertex.normal)))
    print("Reshaped vertices per hand:", counts)
    return changes


def apply_to_delivery(path, names, changes):
    # The approved exports contain separate clips, split normals, UV seams and
    # skin binds. Update the two mesh attributes in their original layouts.
    data = bytearray(path.read_bytes())
    json_size = struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20:20 + json_size])
    binary = 28 + json_size

    def layout(attribute):
        accessor = document["accessors"][attribute]
        view = document["bufferViews"][accessor["bufferView"]]
        assert accessor["componentType"] == 5126 and accessor["type"] == "VEC3"
        return (binary + view.get("byteOffset", 0) + accessor.get("byteOffset", 0),
                view.get("byteStride", VEC3.size), accessor["count"])

    positions = list(changes)
    tree = KDTree(len(positions))
    for i, position in enumerate(positions):
        tree.insert(position, i)
    tree.balance()
    found = set()
    for node in document["nodes"]:
        if node.get("name") not in names:
            continue
        for part in document["meshes"][node["mesh"]]["primitives"]:
            pos, stride, count = layout(part["attributes"]["POSITION"])
            norm, normal_stride, _ = layout(part["attributes"]["NORMAL"])
            for i in range(count):
                offset = pos + stride * i
                _, match, distance = tree.find(VEC3.unpack_from(data, offset))
                if distance > 0.000002:
                    continue
                position = positions[match]
                target, rotate_normal = changes[position]
                no = norm + normal_stride * i
                normal = Vector(VEC3.unpack_from(data, no))
                VEC3.pack_into(data, offset, *target)
                VEC3.pack_into(data, no, *(rotate_normal @ normal).normalized())
                found.add(position)
    missing = changes.keys() - found
    if missing:
        raise ValueError(f"{path.name}: expected original glove geometry, missing {len(missing)} vertices")
    return data


if __name__ == "__main__":
    changes = shape_thumbs(bpy.data.objects["PLAYER_Mesh"])
    targets = {
        MODELS / "player_test_v020/player_export_test_v020.glb": {"PLAYER_Mesh"},
        MODELS / "player_dismemberment/player_dismemberment.glb": {
            "Part_left_arm__PLAYER_Mesh", "Part_right_arm__PLAYER_Mesh"},
    }
    original_root = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else ROOT
    deliveries = {path: apply_to_delivery(original_root / path.relative_to(ROOT), names, changes)
                  for path, names in targets.items()}
    for path, data in deliveries.items():
        path.write_bytes(data)
