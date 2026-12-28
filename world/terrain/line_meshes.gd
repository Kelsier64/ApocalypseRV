extends RefCounted
class_name LineMeshes
## The broken pieces of a utility pole, matching the standing one in
## world/roadside_kit/pole.tscn. The lying pole runs along local +Z from its break.
const ARMS: Array[float] = [-1.1, 0.0, 1.1]
const THICK := 0.25
const BREAK := 0.7 ## Height the pole snapped at.
const SHAFT := 8.3
const CROSS := 7.3 ## The crossarm's place on the lying shaft.

static func arm(x: float) -> Vector3:
	return Vector3(x, OpenRoadside.POLE_TOP, 0)

static func lying_arm(x: float) -> Vector3:
	return _tilt() * Vector3(x, 0.0, 0.0) + Vector3(0, 0.1, CROSS + 0.3)

## One end of the arm dug in, the other up in the air.
static func _tilt() -> Basis:
	return Basis(Vector3.BACK, 0.16)

static func lying() -> PropMesh:
	var shape := PropMesh.new()
	shape.box(Vector3(THICK, THICK, SHAFT), Transform3D(Basis.IDENTITY, Vector3(0, 0, SHAFT * 0.5 + 0.35)), RoadsideKit.BARK, true)
	_splinters(shape, Vector3(0, 0, 0.4), Vector3.FORWARD, 11)
	var turn := _tilt()
	shape.box(Vector3(3.0, 0.2, 0.18), Transform3D(turn, Vector3(0, 0.08, CROSS)), RoadsideKit.BARK, true)
	for x in ARMS: shape.box(Vector3(0.12, 0.12, 0.4), Transform3D(turn, turn * Vector3(x, 0, 0) + Vector3(0, 0.08, CROSS + 0.28)), RoadsideKit.STEEL)
	return shape

static func stump() -> PropMesh:
	var shape := PropMesh.new()
	shape.block(Vector3(THICK, BREAK, THICK), Vector3.ZERO, RoadsideKit.BARK, true)
	_splinters(shape, Vector3(0, BREAK - 0.04, 0), Vector3.UP, 7)
	return shape

static func _splinters(shape: PropMesh, from: Vector3, along: Vector3, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var side := along.cross(Vector3.RIGHT)
	for i in 6:
		var foot := from + Vector3.RIGHT * rng.randf_range(-0.08, 0.08) + side * rng.randf_range(-0.08, 0.08)
		shape.limb(foot, foot + along * rng.randf_range(0.14, 0.42) + Vector3.RIGHT * rng.randf_range(-0.05, 0.05), 0.055, 0.008, RoadsideKit.BARK.lightened(0.22), 4)
