extends RefCounted
class_name TrenchMeshes
## What still tells a trench from a ditch: rotten duckboards on its floor and
## posts with planks that held its walls. Both lie along local +Z.
const LENGTH := 2.6
const WOOD := Color("6f6250")
const OLD := Color("5c5244")
static var _meshes: Dictionary[StringName, ArrayMesh] = {}

static func mesh(id: StringName) -> ArrayMesh:
	if not _meshes.has(id):
		var variant := String(id).right(1).to_int()
		_meshes[id] = _boards(variant) if id.begins_with("boards") else _wall(variant)
	return _meshes[id]

static func _random(id: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = id.hash()
	return rng

static func _boards(variant: int) -> ArrayMesh:
	var rng := _random("boards:%d" % variant)
	var shape := PropMesh.new()
	for x: float in [-0.24, 0.24]:
		shape.box(Vector3(0.09, 0.08, LENGTH), Transform3D(Basis(Vector3.UP, rng.randf_range(-0.03, 0.03)), Vector3(x, 0.0, 0)), OLD)
	var count := 13
	for i in count:
		if rng.randf() < 0.24: continue
		var broken := rng.randf() < 0.2
		var turn := Basis(Vector3.UP, rng.randf_range(-0.09, 0.09)) * Basis(Vector3.BACK, rng.randf_range(-0.05, 0.05))
		var at := Vector3(-0.16 if broken else 0.0, 0.055, lerpf(-0.46, 0.46, i / float(count - 1)) * LENGTH)
		shape.box(Vector3(0.4 if broken else 0.72, 0.035, 0.13), Transform3D(turn, at), WOOD.darkened(rng.randf_range(0.0, 0.3)))
	return shape.commit()

## Stands at the foot of a wall that rises towards local +X.
static func _wall(variant: int) -> ArrayMesh:
	var rng := _random("wall:%d" % variant)
	var shape := PropMesh.new()
	for z: float in [-1.0, 1.0]:
		var high := rng.randf_range(0.75, 1.35)
		var foot := Vector3(0, -0.25, z)
		shape.limb(foot, foot + Vector3(0.42 * high + rng.randf_range(-0.12, 0.1), high + 0.25, rng.randf_range(-0.12, 0.12)), 0.065, 0.05, OLD, 6)
	for i in 3:
		if rng.randf() < 0.25: continue
		var level := 0.18 + i * 0.27
		var sag := rng.randf_range(-0.1, 0.1) if i < 2 else rng.randf_range(0.1, 0.35)
		var pose := Transform3D(Basis(Vector3.RIGHT, sag) * Basis(Vector3.BACK, -0.45), Vector3(0.1 + level * 0.44, level, rng.randf_range(-0.15, 0.15)))
		shape.box(Vector3(0.035, 0.22, LENGTH * rng.randf_range(0.7, 1.05)), pose, WOOD.darkened(rng.randf_range(0.0, 0.3)))
	return shape.commit()
