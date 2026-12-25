extends Node3D
class_name BunkerEntrance
## Earth-covered military bunker entrance: a grassed mound cut open at the front,
## two retaining wings and a blast door. Everything is drawn from the site seed.
## The mound stands on level ground, so the entrance needs no hole in the terrain.
const WALL := 0.45
const HEADWALL := 0.55
const DOOR := Vector2(2.4, 2.65)
## Free height kept between buried navigation blockers and the turf.
const COVER := 0.5
const CELL := 0.75
const LIMIT_Z := 7.4
const TURF := Color("4c5545")
const STEEL := Color("4f5652")
const DARK := Color("23262a")
const RUST := Color("5e4637")
const CEMENT := Color("6d6f68")
const PAINTS: Array[StringName] = [&"blast_olive", &"blast_slate", &"blast_oxide"]
const LAMP := preload("res://world/poi_kit/materials/bunker/lamp.tres")
enum Leaf { HINGED, SLIDING, DOUBLE }
enum Portal { PLAIN, FRAME, HOOD }

var rng := RandomNumberGenerator.new()
var kit: BuildingKit
var shape: PropMesh
var show_meshes := true
var leaf := Leaf.HINGED
var portal := Portal.PLAIN
var _lumps := FastNoiseLite.new()
var _crest := 4.7
var _center := Vector2.ZERO
var _reach := 11.0
var _face := 1.7
var _half := 2.2
var _head_top := 4.5
var _cut := PackedVector2Array()
## One entry per side: root, tip, dir (plan), out (plan), length, tops.
var _wings: Array[Dictionary] = []
var _paint := &"blast_olive"
## Slumped soil inside the cut: centre x, z, radius, height.
var _heaps: Array[Vector4] = []
var _fittings: Array[Vector2] = []
var _earth: MeshInstance3D
var _tufts: Array[MultiMeshInstance3D] = []


static func _static_init() -> void:
	BuildingKitMaterials.register(&"blast_olive", &"trim", Color("565c49"))
	BuildingKitMaterials.register(&"blast_slate", &"trim", Color("4e595e"))
	BuildingKitMaterials.register(&"blast_oxide", &"trim", Color("54463d"))


func configure(site_seed: int, with_meshes: bool) -> void:
	rng.seed = site_seed
	show_meshes = with_meshes
	kit = BuildingKit.new(site_seed)
	shape = PropMesh.new()
	_plan()
	_headwall()
	_retaining_wings()
	_door()
	_apron()
	_lamp()
	_vents()
	_railing()
	_clutter()
	kit.build($Visuals, show_meshes, false)
	kit.build($Collision, false, true)
	if show_meshes and not shape.is_empty():
		var mesh := MeshInstance3D.new()
		mesh.name = "PropMesh"
		mesh.mesh = shape.commit()
		$Visuals.add_child(mesh)
	_build_solids()
	_build_earth()
	if show_meshes: _grow()


# --- Plan -------------------------------------------------------------------

func _plan() -> void:
	leaf = rng.randi_range(0, 2) as Leaf
	_paint = PAINTS[rng.randi_range(0, PAINTS.size() - 1)]
	portal = Portal.PLAIN if leaf == Leaf.SLIDING else rng.randi_range(0, 2) as Portal
	_lumps.seed = rng.randi()
	_lumps.frequency = 0.13
	_crest = rng.randf_range(4.3, 5.1)
	_center = Vector2(rng.randf_range(-1.1, 1.1), -1.6)
	_reach = 11.8 - absf(_center.x) - rng.randf_range(0.0, 0.9)
	_face = rng.randf_range(1.3, 2.1)
	_half = rng.randf_range(2.6, 2.9) if leaf == Leaf.SLIDING else rng.randf_range(2.0, 2.6)
	_head_top = 0.0
	for i in 13:
		var x := lerpf(-1.0, 1.0, i / 12.0) * (_half + 1.1)
		_head_top = maxf(_head_top, _mound(x, _face - HEADWALL))
	_head_top = maxf(_head_top + 0.3, DOOR.y + 1.15)
	for side: float in [-1.0, 1.0]: _wings.append(_wing(side))
	var left := _wings[0]
	var right := _wings[1]
	_cut = PackedVector2Array([left.root, right.root, right.tip, Vector2(right.tip.x, 12), Vector2(left.tip.x, 12), left.tip])


func _wing(side: float) -> Dictionary:
	var flare := rng.randf_range(0.1, 0.52)
	var dir := Vector2(sin(flare) * side, cos(flare))
	var root := Vector2(side * (_half + WALL * 0.5), _face - 0.25)
	var out := Vector2(dir.y * side, -dir.x * side)
	var length := 2.0
	while (root + dir * length).y < LIMIT_Z and _need(root, dir, out, length) > 0.12: length += 0.25
	return {"side": side, "root": root, "dir": dir, "out": out, "length": length, "tip": root + dir * length,
		"stepped": rng.randf() < 0.45}


## Earth held back at one distance along a wing.
func _need(root: Vector2, dir: Vector2, out: Vector2, distance: float) -> float:
	var p := root + dir * distance
	var q := p + out * 0.4
	return maxf(_mound(p.x, p.y), _mound(q.x, q.y))


## Undisturbed mound height; negative beyond its foot, so the edge dips
## under the level lot instead of ending in a visible rim.
func _mound(x: float, z: float) -> float:
	var d := Vector2(x, z) - _center
	var r := Vector2(d.x / _reach, d.y / (9.4 if d.y > 0.0 else 8.2))
	var angle := d.normalized() * 6.0
	var t := r.length() / (1.0 - 0.05 * (1.0 + _lumps.get_noise_2d(angle.x + 90.0, angle.y)))
	if t >= 1.0: return maxf(-0.45, -(t - 1.0) * 5.0)
	var s := clampf((t - 0.2) / 0.8, 0.0, 1.0)
	var fall := lerpf(s, smoothstep(0.0, 1.0, s), 0.45)
	return _crest * (1.0 - fall) + _lumps.get_noise_2d(x, z) * 0.55 * (1.0 - s) * minf(1.0, t * 3.0)


# --- Structure --------------------------------------------------------------

func _headwall() -> void:
	var outer := _half + 1.1
	var z := _face - HEADWALL * 0.5
	var side := outer - DOOR.x * 0.5
	for s: float in [-1.0, 1.0]:
		kit.box(Vector3(s * (DOOR.x * 0.5 + side * 0.5), _head_top * 0.5 - 0.2, z), Vector3(side, _head_top + 0.4, HEADWALL), &"weathered", {"solid": true, "embedded": true})
		# Alcove cheeks run back to the leaf and stay under the turf.
		kit.box(Vector3(s * (DOOR.x * 0.5 + 0.2), 1.4, _face - HEADWALL - 0.7), Vector3(0.4, 3.0, 1.4), &"weathered", {"solid": true, "embedded": true})
	kit.box(Vector3(0, (DOOR.y + _head_top) * 0.5, z), Vector3(DOOR.x, _head_top - DOOR.y, HEADWALL), &"weathered", {"solid": true, "embedded": true})
	kit.box(Vector3(0, DOOR.y + 0.13, _face - HEADWALL - 0.7), Vector3(DOOR.x + 0.3, 0.22, 1.38), &"weathered", {"solid": true, "embedded": true, "hung": true})
	kit.box(Vector3(0, _head_top + 0.1, z), Vector3(outer * 2.0 + 0.16, 0.2, HEADWALL + 0.2), &"weathered", {"solid": true, "embedded": true, "bevel": 0.03})
	match portal:
		Portal.FRAME:
			for s: float in [-1.0, 1.0]:
				kit.box(Vector3(s * (DOOR.x * 0.5 + 0.24), DOOR.y * 0.5, _face + 0.13), Vector3(0.48, DOOR.y, 0.34), &"weathered", {"solid": true, "embedded": true, "bevel": 0.04})
			kit.box(Vector3(0, DOOR.y + 0.27, _face + 0.16), Vector3(DOOR.x + 1.16, 0.54, 0.4), &"weathered", {"solid": true, "embedded": true, "bevel": 0.04})
		Portal.HOOD:
			kit.box(Vector3(0, DOOR.y + 0.33, _face + 0.6), Vector3(DOOR.x + 1.3, 0.3, 1.4), &"weathered", {"solid": true, "embedded": true, "bevel": 0.04})
			for s: float in [-1.0, 1.0]:
				kit.raked_wall(Vector2(s * (DOOR.x * 0.5 + 0.42), _face - 0.1), Vector2(s * (DOOR.x * 0.5 + 0.42), _face + 1.1),
					PackedVector2Array([Vector2(0, DOOR.y + 0.2), Vector2(1.2, DOOR.y + 0.2)]), &"weathered", {"thickness": 0.28, "base": DOOR.y - 0.55})


func _retaining_wings() -> void:
	var broken := rng.randi_range(-1, 1)
	for wing in _wings:
		var length: float = wing.length
		var tops := PackedVector2Array()
		var ruin := length * rng.randf_range(0.58, 0.76) if int(wing.side) == broken else INF
		if wing.stepped:
			var steps := rng.randi_range(3, 4)
			for i in steps:
				var from := length * i / steps
				var to := length * (i + 1) / steps
				var high := 0.7
				for k in 7: high = maxf(high, _need(wing.root, wing.dir, wing.out, lerpf(from, to, k / 6.0)) + 0.22)
				high = minf(high, _head_top)
				if from >= ruin: break
				to = minf(to, ruin)
				tops.append(Vector2(from, high))
				tops.append(Vector2(to, high))
				var middle: Vector2 = wing.root + wing.dir * (from + to) * 0.5
				kit.box(Vector3(middle.x, high + 0.07, middle.y), Vector3(WALL + 0.14, 0.14, to - from + (0.1 if to == length else 0.0)), &"weathered",
					{"basis": _along(wing.dir), "embedded": true, "bevel": 0.025})
		else:
			var a := _need(wing.root, wing.dir, wing.out, 0.0) + 0.2
			var b := 0.75
			var lift := 0.0
			for k in 21:
				var t := k / 20.0
				lift = maxf(lift, _need(wing.root, wing.dir, wing.out, length * t) + 0.2 - lerpf(a, b, t))
			a = minf(a + lift, _head_top)
			b += lift
			var stop := minf(length, ruin)
			b = lerpf(a, b, stop / length)
			tops = PackedVector2Array([Vector2(0, a), Vector2(stop, b)])
			kit.beam(_on(wing.root, a + 0.05), _on(wing.root + wing.dir * stop, b + 0.05), Vector2(WALL + 0.14, 0.14), &"weathered", {"bevel": 0.025})
		if ruin < length: _break_wing(wing, tops, ruin)
		wing.tops = tops
		kit.raked_wall(wing.root, wing.tip, tops, &"weathered", {"thickness": WALL, "base": -0.3})


## The outer end has come down: a ragged stump at soil height, bent bars, and
## the slab and earth it held lying in the cut. Half the cut always stays clear.
func _break_wing(wing: Dictionary, tops: PackedVector2Array, ruin: float) -> void:
	var length: float = wing.length
	var s := ruin
	while s < length - 0.05:
		var next := minf(s + rng.randf_range(0.22, 0.45), length)
		var high := 0.18 + maxf(_need(wing.root, wing.dir, wing.out, s), _need(wing.root, wing.dir, wing.out, next)) + rng.randf_range(0.0, 0.22)
		tops.append(Vector2(s, minf(high, tops[-1].y + 0.12)))
		tops.append(Vector2(next, minf(high, tops[-1].y) * rng.randf_range(0.9, 1.0)))
		s = next
	for i in 5:
		var from: Vector2 = wing.root + wing.dir * (ruin + 0.02) + wing.out * rng.randf_range(-0.15, 0.15)
		var y := tops[1].y if tops.size() < 3 else lerpf(tops[-1].y, _need(wing.root, wing.dir, wing.out, ruin) + 0.5, 0.35)
		y = maxf(0.4, y - rng.randf_range(0.0, 0.5))
		var reach: Vector2 = wing.dir * rng.randf_range(0.3, 0.7)
		shape.limb(_on(from, y), _on(from + reach, y - rng.randf_range(-0.05, 0.3)), 0.012, 0.012, RUST, 4)
	var z: float = (wing.root + wing.dir * (ruin + 0.5)).y
	var room := _width_at(z)
	var radius := minf(1.7, room - 0.25)
	_heaps.append(Vector4(wing.side * (room + 0.1), z, radius, rng.randf_range(0.6, 0.95)))
	for i in 7:
		var at := Vector2(wing.side * maxf(1.15, room - rng.randf_range(0.15, radius * 0.95)), z + rng.randf_range(-1.1, 1.0))
		var size := Vector3(rng.randf_range(0.2, 0.75), rng.randf_range(0.18, 0.34), rng.randf_range(0.2, 0.6))
		var pose := Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-PI, PI), rng.randf_range(-0.4, 0.4))), _on(at, _heap(at) + size.y * 0.3))
		shape.jagged(size, pose, CEMENT.darkened(rng.randf_range(0.0, 0.2)), rng, 0.13, size.x > 0.45)


## Height of slumped soil at a plan point, zero outside every heap.
func _heap(p: Vector2) -> float:
	var result := 0.0
	for heap in _heaps:
		var t := p.distance_to(Vector2(heap.x, heap.y)) / heap.z
		if t < 1.0: result = maxf(result, heap.w * (1.0 - smoothstep(0.0, 1.0, t)))
	return result


static func _along(dir: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(dir.x, dir.y))


static func _on(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


func _door() -> void:
	var z := _face + 0.16 if leaf == Leaf.SLIDING else _face - 1.0
	var size := DOOR + Vector2(0.34, 0.14) if leaf == Leaf.SLIDING else DOOR
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	match leaf:
		Leaf.HINGED: _hinged_leaf(size, z, side)
		Leaf.SLIDING: _sliding_leaf(size, z, side)
		Leaf.DOUBLE: _double_leaf(size, z, side)
	$Entrance.position = Vector3(0, 0, z)
	var blocker := $Entrance/DoorCollision as CollisionShape3D
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, size.y, 0.3)
	blocker.shape = box
	blocker.position = Vector3(0, size.y * 0.5, 0)
	$ReturnPoint.position = Vector3(0, 0.08, z + 2.0)


func _panel(center: Vector3, size: Vector2, finish: StringName) -> void:
	kit.box(center, Vector3(size.x, size.y, 0.18), finish, {"embedded": true, "bevel": 0.015, "hung": true})
	const RIM := 0.13
	var z := center.z + 0.11
	for s: float in [-1.0, 1.0]:
		kit.box(Vector3(center.x + s * (size.x - RIM) * 0.5, center.y, z), Vector3(RIM, size.y - 0.02, 0.08), finish, {"embedded": true, "bevel": 0.01, "hung": true})
		kit.box(Vector3(center.x, center.y + s * (size.y - RIM) * 0.5, z - 0.005), Vector3(size.x - 0.02, RIM, 0.08), finish, {"embedded": true, "bevel": 0.01, "hung": true})


func _rib(from: Vector2, to: Vector2, z: float, finish: StringName, width := 0.09) -> void:
	kit.beam(Vector3(from.x, from.y, z + 0.1), Vector3(to.x, to.y, z + 0.1), Vector2(0.06, width) if absf(from.y - to.y) < 0.01 else Vector2(width, 0.06), finish, {"bevel": 0.008})


func _handwheel(at: Vector3, radius: float) -> void:
	const SPOKES := 12
	for i in SPOKES:
		var a := TAU * i / SPOKES
		var b := TAU * (i + 1) / SPOKES
		shape.limb(at + Vector3(cos(a), sin(a), 0) * radius, at + Vector3(cos(b), sin(b), 0) * radius, 0.022, 0.022, DARK, 6)
	var twist := rng.randf() * TAU
	for i in 3:
		var a := twist + TAU * i / 3.0
		shape.limb(at, at + Vector3(cos(a), sin(a), 0) * radius, 0.016, 0.016, DARK, 5)
	shape.limb(at - Vector3(0, 0, 0.16), at + Vector3(0, 0, 0.03), 0.05, 0.045, STEEL, 8)


func _steel_frame(z: float) -> void:
	for s: float in [-1.0, 1.0]:
		kit.box(Vector3(s * (DOOR.x * 0.5 - 0.05), DOOR.y * 0.5, z + 0.02), Vector3(0.12, DOOR.y + 0.02, 0.3), &"trim", {"embedded": true, "bevel": 0.01})
	kit.box(Vector3(0, DOOR.y - 0.065, z + 0.015), Vector3(DOOR.x, 0.13, 0.3), &"trim", {"embedded": true, "bevel": 0.01, "hung": true})
	kit.box(Vector3(0, 0.05, z + 0.05), Vector3(DOOR.x, 0.07, 0.42), &"trim", {"embedded": true, "bevel": 0.01})


## One thick leaf dogged shut, hung on three barrel hinges.
func _hinged_leaf(size: Vector2, z: float, side: float) -> void:
	_steel_frame(z)
	var clear := size - Vector2(0.24, 0.2)
	var center := Vector3(0, 0.09 + clear.y * 0.5, z)
	_panel(center, clear, _paint)
	for y: float in [0.62, 1.72]:
		_rib(Vector2(-clear.x * 0.5 + 0.1, y), Vector2(clear.x * 0.5 - 0.1, y), z, _paint)
	_handwheel(Vector3(-side * 0.25, 1.18, z + 0.27), 0.27)
	for y: float in [0.45, 1.3, 2.15]:
		var x := side * (clear.x * 0.5 - 0.02)
		shape.limb(Vector3(x, y - 0.16, z + 0.2), Vector3(x, y + 0.16, z + 0.2), 0.065, 0.065, STEEL, 8, DARK)
		shape.box(Vector3(0.55, 0.13, 0.05), Transform3D(Basis.IDENTITY, Vector3(x - side * 0.28, y, z + 0.17)), STEEL)
		var catch := -side * (clear.x * 0.5 - 0.04)
		shape.box(Vector3(0.26, 0.07, 0.05), Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.25, 0.25)), Vector3(catch, y, z + 0.2)), DARK)


## A slab on an overhead rail in front of the wall.
func _sliding_leaf(size: Vector2, z: float, side: float) -> void:
	_panel(Vector3(0, 0.05 + size.y * 0.5, z), size, _paint)
	for i in 4:
		var x := lerpf(-0.5, 0.5, (i + 0.5) / 4.0) * (size.x - 0.2)
		_rib(Vector2(x, 0.2), Vector2(x, size.y - 0.1), z - 0.015, _paint, 0.12)
	var rail := _half + 0.3
	kit.box(Vector3(0, size.y + 0.28, _face + 0.12), Vector3(rail * 2.0, 0.16, 0.3), &"trim", {"embedded": true, "bevel": 0.012, "hung": true})
	for s: float in [-1.0, 1.0]:
		var x := s * size.x * 0.32
		shape.box(Vector3(0.12, 0.42, 0.04), Transform3D(Basis.IDENTITY, Vector3(x, size.y + 0.12, z + 0.16)), STEEL)
		shape.limb(Vector3(x, size.y + 0.27, z + 0.13), Vector3(x, size.y + 0.27, z + 0.23), 0.1, 0.1, DARK, 10)
	var grip := Vector3(-side * size.x * 0.38, 1.15, z + 0.26)
	shape.limb(grip - Vector3.UP * 0.28, grip + Vector3.UP * 0.28, 0.022, 0.022, DARK, 6)
	for s: float in [-1.0, 1.0]: shape.limb(grip + Vector3.UP * 0.25 * s, grip + Vector3(0, 0.25 * s, -0.16), 0.018, 0.018, DARK, 5)
	kit.box(Vector3(0, 0.05, z + 0.15), Vector3(size.x + 0.2, 0.08, 0.06), &"trim", {"embedded": true})


## Two leaves braced corner to corner and barred across.
func _double_leaf(size: Vector2, z: float, side: float) -> void:
	_steel_frame(z)
	var clear := Vector2(size.x - 0.24, size.y - 0.2)
	var half := clear.x * 0.5 - 0.012
	for s: float in [-1.0, 1.0]:
		var x := s * (half * 0.5 + 0.012)
		# One leaf has settled on its hinges.
		var sag := 0.0 if s == side else rng.randf_range(0.0, 0.03)
		_panel(Vector3(x, 0.09 + clear.y * 0.5 - sag, z - sag), Vector2(half, clear.y), _paint)
		_rib(Vector2(x - half * 0.5 + 0.12, 1.3), Vector2(x + half * 0.5 - 0.12, 1.3), z, _paint)
		_rib(Vector2(x - s * (half * 0.5 - 0.14), 0.26), Vector2(x + s * (half * 0.5 - 0.14), 1.24), z - 0.012, _paint, 0.07)
		_rib(Vector2(x - s * (half * 0.5 - 0.14), 2.38), Vector2(x + s * (half * 0.5 - 0.14), 1.36), z - 0.012, _paint, 0.07)
		for y: float in [0.5, 2.1]:
			shape.limb(Vector3(s * (clear.x * 0.5), y - 0.13, z + 0.19), Vector3(s * (clear.x * 0.5), y + 0.13, z + 0.19), 0.055, 0.055, STEEL, 8, DARK)
		shape.box(Vector3(0.09, 0.2, 0.16), Transform3D(Basis.IDENTITY, Vector3(s * 0.42, 1.02, z + 0.2)), STEEL)
	shape.box(Vector3(1.25, 0.1, 0.06), Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.03, 0.03)), Vector3(0, 1.03, z + 0.22)), DARK)


func _apron() -> void:
	var stop := minf(_wings[0].tip.y, _wings[1].tip.y)
	kit.box(Vector3(0, -0.05, _face - 0.62), Vector3(DOOR.x + 0.2, 0.18, 1.9), &"slab", {"embedded": true})
	var z := _face + 0.34
	# A trench drain keeps the threshold dry.
	kit.box(Vector3(0, -0.02, z + 0.14), Vector3(_half * 2.0 - 0.1, 0.09, 0.3), &"trim", {"embedded": true})
	for i in int(_half * 2.0 / 0.11) - 2:
		shape.box(Vector3(0.05, 0.025, 0.3), Transform3D(Basis.IDENTITY, Vector3(-_half + 0.2 + i * 0.11, 0.032, z + 0.14)), STEEL)
	z += 0.31
	while z < stop:
		var depth := rng.randf_range(1.5, 1.9)
		var half := _width_at(z) + 0.12
		var seam := rng.randf_range(-0.3, 0.3) * half
		for span: Vector2 in [Vector2(-half, seam), Vector2(seam, half)]:
			# Outer slabs crack, tip and go missing first.
			var lost := z > _face + 2.0 and rng.randf() < 0.2
			var tip := Basis.from_euler(Vector3(rng.randf_range(-0.012, 0.012), rng.randf_range(-0.012, 0.012), rng.randf_range(-0.008, 0.008)))
			if lost: continue
			kit.box(Vector3((span.x + span.y) * 0.5, -0.06, z + depth * 0.5), Vector3(span.y - span.x - 0.04, 0.18, depth - 0.05), &"slab", {"embedded": true, "basis": tip, "bevel": 0.012})
		z += depth


## The one light that still works: a caged bulkhead over the door.
func _lamp() -> void:
	var at := Vector3(rng.randf_range(-0.7, 0.7), DOOR.y + 0.78, _face)
	if portal == Portal.HOOD: at = Vector3(0, DOOR.y - 0.02, _face + 0.75)
	elif portal == Portal.FRAME: at.y += 0.1
	var down := portal == Portal.HOOD
	var turn := Basis(Vector3.RIGHT, PI * 0.5) if down else Basis.IDENTITY
	if down: at.y = DOOR.y + 0.18
	var pose := Transform3D(turn, at)
	shape.box(Vector3(0.44, 0.24, 0.08), pose * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.04)), DARK)
	for x: float in [-0.15, 0.0, 0.15]:
		shape.beam(pose * Vector3(x, -0.12, 0.08), pose * Vector3(x, -0.08, 0.17), 0.014, 0.014, STEEL)
		shape.beam(pose * Vector3(x, 0.12, 0.08), pose * Vector3(x, 0.08, 0.17), 0.014, 0.014, STEEL)
		shape.beam(pose * Vector3(x, -0.08, 0.17), pose * Vector3(x, 0.08, 0.17), 0.014, 0.014, STEEL)
	shape.beam(pose * Vector3(-0.2, 0, 0.17), pose * Vector3(0.2, 0, 0.17), 0.014, 0.014, STEEL)
	if not down:
		shape.limb(at + Vector3(0.17, 0.1, 0.03), Vector3(at.x + 0.17, _head_top + 0.02, _face + 0.03), 0.018, 0.018, STEEL, 5)
	if not show_meshes: return
	var bulb := MeshInstance3D.new()
	bulb.name = "Bulb"
	var glass := CapsuleMesh.new()
	glass.radius = 0.055
	glass.height = 0.32
	glass.radial_segments = 10
	glass.rings = 3
	bulb.mesh = glass
	bulb.transform = pose * Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, 0, 0.11))
	bulb.material_override = LAMP
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Visuals.add_child(bulb)
	var light := OmniLight3D.new()
	light.name = "Lamp"
	light.position = pose * Vector3(0, 0, 0.42)
	light.light_color = Color("e8cf94")
	light.light_energy = 5.0
	light.omni_range = 9.0
	light.omni_attenuation = 1.5
	light.distance_fade_enabled = true
	light.distance_fade_begin = 45
	light.distance_fade_length = 15
	$Visuals.add_child(light)


## Clear half width of the cut, the narrower of its two sides.
func _width_at(z: float) -> float:
	var result := INF
	for wing in _wings:
		var t: float = clampf((z - wing.root.y) / wing.dir.y, 0.0, wing.length)
		result = minf(result, absf(wing.root.x + wing.dir.x * t) - WALL * 0.5)
	return result


## Air shafts, and sometimes a radio mast, are what gives the mound away.
func _vents() -> void:
	var shafts := 0
	for i in rng.randi_range(2, 4):
		var at := Vector2.INF
		for attempt in 12:
			var candidate := Vector2(rng.randf_range(-5.5, 5.5), rng.randf_range(-6.0, _face - 2.4))
			if _mound(candidate.x, candidate.y) < 2.4: continue
			if _fittings.any(func(other: Vector2) -> bool: return other.distance_to(candidate) < 2.3): continue
			at = candidate
			break
		if not at.is_finite(): continue
		_fittings.append(at)
		var foot := _on(at, _mound(at.x, at.y))
		var kind := rng.randi_range(0, 2)
		if kind == 2 and shafts > 0: kind = 0
		var tone := RUST if rng.randf() < 0.4 else STEEL
		match kind:
			0:
				var tall := rng.randf_range(0.7, 1.3)
				shape.prism(0.2, 0.2, tall + 0.4, Transform3D(Basis.IDENTITY, foot - Vector3.UP * 0.4), tone, 10)
				shape.prism(0.44, 0.44, 0.1, Transform3D(Basis.IDENTITY, foot + Vector3.UP * tall), tone, 12, DARK)
				shape.prism(0.44, 0.16, 0.16, Transform3D(Basis.IDENTITY, foot + Vector3.UP * (tall + 0.1)), tone, 12)
				shape.solids.append({"size": Vector3(0.6, tall + 0.6, 0.6), "pose": Transform3D(Basis.IDENTITY, foot + Vector3.UP * (tall * 0.5 - 0.05))})
			1:
				var turn := Basis(Vector3.UP, rng.randf() * TAU)
				var tall := rng.randf_range(0.8, 1.2)
				var previous := foot + Vector3.UP * tall
				shape.limb(foot - Vector3.UP * 0.4, previous, 0.13, 0.13, tone, 9)
				for step in range(1, 7):
					var a := PI * step / 6.0
					var next := foot + Vector3.UP * tall + turn * Vector3(0.24 - cos(a) * 0.24, sin(a) * 0.24, 0)
					shape.limb(previous, next, 0.13, 0.13, tone, 9, DARK)
					previous = next
				shape.limb(previous, previous - Vector3.UP * 0.16, 0.15, 0.15, tone, 9, DARK)
				shape.solids.append({"size": Vector3(0.72, tall + 0.7, 0.3), "pose": Transform3D(turn, foot + Vector3.UP * (tall * 0.5) + turn * Vector3(0.24, 0, 0))})
			2:
				shafts += 1
				var turn := Basis(Vector3.UP, rng.randf_range(-0.3, 0.3))
				kit.box(foot + Vector3.UP * 0.15, Vector3(1.15, 1.5, 1.15), &"weathered", {"basis": turn, "solid": true, "embedded": true, "hung": true, "bevel": 0.03})
				kit.box(foot + Vector3.UP * 1.05, Vector3(0.9, 0.34, 0.9), &"trim", {"basis": turn, "embedded": true, "hung": true})
				for s: float in [-1.0, 1.0]:
					for t: float in [-1.0, 1.0]:
						kit.box(foot + Vector3.UP * 1.05 + turn * Vector3(s * 0.48, 0, t * 0.48), Vector3(0.17, 0.36, 0.17), &"weathered", {"basis": turn, "embedded": true, "hung": true})
				kit.box(foot + Vector3.UP * 1.3, Vector3(1.4, 0.18, 1.4), &"weathered", {"basis": turn, "solid": true, "embedded": true, "hung": true, "bevel": 0.03})
	if rng.randf() < 0.5: _mast()


func _mast() -> void:
	var at := Vector2(rng.randf_range(2.6, 4.2) * (-1.0 if rng.randf() < 0.5 else 1.0), rng.randf_range(-2.2, -0.6))
	if _fittings.any(func(other: Vector2) -> bool: return other.distance_to(at) < 1.3): return
	_fittings.append(at)
	var foot := _on(at, _mound(at.x, at.y))
	var tall := rng.randf_range(5.0, 7.5)
	var lean := Basis.from_euler(Vector3(rng.randf_range(-0.09, 0.09), 0, rng.randf_range(-0.09, 0.09)))
	var tip := foot + lean * Vector3.UP * tall
	shape.limb(foot - Vector3.UP * 0.4, tip, 0.06, 0.03, STEEL, 6)
	for i in 3:
		var y := tall - 0.25 - i * 0.55
		var span := 0.75 - i * 0.14
		shape.limb(foot + lean * Vector3(-span, y, 0), foot + lean * Vector3(span, y, 0), 0.014, 0.014, STEEL, 4)
	for i in 3:
		var a := TAU * i / 3.0 + 0.4
		var anchor := at + Vector2(cos(a), sin(a)) * 2.3
		# The cut has no ground to anchor in, and one stay has let go.
		if Geometry2D.is_point_in_polygon(anchor, _cut) or anchor.y > _face - HEADWALL: continue
		if i == 2: shape.wire(foot + lean * Vector3.UP * tall * 0.7, foot + Vector3(cos(a) * 0.35, 0.05, sin(a) * 0.35), -0.05, 0.012, DARK, 5)
		else: shape.wire(foot + lean * Vector3.UP * tall * 0.7, _on(anchor, _mound(anchor.x, anchor.y)), 0.06, 0.012, DARK, 5)
	shape.solids.append({"size": Vector3(0.16, tall, 0.16), "pose": Transform3D(lean, (foot + tip) * 0.5)})


## Guard rail along the headwall, with lengths rusted away.
func _railing() -> void:
	if rng.randf() < 0.25: return
	var span := _half + 0.9
	var count := roundi(span * 2.0 / 1.35)
	var step := span * 2.0 / count
	var y := _head_top + 0.18
	var z := _face - HEADWALL * 0.5
	for i in count + 1:
		var x := -span + step * i
		var lean := rng.randf_range(-0.05, 0.05)
		shape.limb(Vector3(x, y, z), Vector3(x + lean, y + 0.98, z + lean), 0.024, 0.024, STEEL, 6)
		if i == count: break
		if rng.randf() < 0.3:
			if rng.randf() < 0.6: shape.limb(Vector3(x, y + 0.9, z), Vector3(x + step * 0.55, y + 0.25, z + 0.2), 0.02, 0.02, RUST, 6)
			continue
		for high: float in [0.5, 0.94]: shape.limb(Vector3(x, y + high, z), Vector3(x + step, y + high, z), 0.02, 0.02, STEEL, 6)
		shape.solids.append({"size": Vector3(step, 0.95, 0.08), "pose": Transform3D(Basis.IDENTITY, Vector3(x + step * 0.5, y + 0.48, z))})


func _clutter() -> void:
	var free := 1.0 if _heaps.is_empty() else -signf(_heaps[0].x)
	if _heaps.is_empty() and rng.randf() < 0.5: free = -1.0
	for i in rng.randi_range(0, 3):
		var z := _face + 0.95 + i * 0.72
		var tone := RUST if rng.randf() < 0.55 else STEEL
		VignetteKit.oil_drum(shape, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(free * (_width_at(z) - 0.42), 0.03, z)), tone)
	if rng.randf() < 0.65:
		for s: float in [-1.0, 1.0]:
			var at := Vector3(s * rng.randf_range(1.75, 2.0), 0, 7.5)
			if rng.randf() < 0.3:
				var roll := Basis(Vector3.UP, rng.randf_range(-0.6, 0.6)) * Basis(Vector3.RIGHT, PI * 0.5)
				kit.box(at + Vector3(s * 0.4, 0.12, -0.2), Vector3(0.28, 0.95, 0.28), &"weathered", {"basis": roll, "solid": true, "embedded": true, "bevel": 0.05})
			else:
				kit.box(at + Vector3.UP * 0.25, Vector3(0.3, 1.1, 0.3), &"weathered", {"solid": true, "embedded": true, "bevel": 0.05})
	var stones: Array[Vector2] = []
	for i in 10: stones.append(Vector2(rng.randf_range(-_half, _half), rng.randf_range(_face + 0.5, LIMIT_Z)))
	for p in stones:
		var size := rng.randf_range(0.05, 0.15)
		shape.jagged(Vector3(size * 1.4, size, size), Transform3D(Basis(Vector3.UP, rng.randf() * TAU), _on(p, _heap(p) + 0.05)), CEMENT, rng, 0.18)


# --- Earth ------------------------------------------------------------------

func _build_earth() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var known := {}
	var columns := ceili(24.0 / CELL)
	var rows := ceili(18.0 / CELL)
	for j in rows:
		for i in columns:
			var origin := Vector2(-12.0 + i * CELL, -10.0 + j * CELL)
			var cell := PackedVector2Array([origin, origin + Vector2(CELL, 0), origin + Vector2(CELL, CELL), origin + Vector2(0, CELL)])
			var low := INF
			var high := -INF
			for p in cell:
				if not known.has(p): known[p] = [_mound(p.x, p.y), _slope(p) if show_meshes else Vector3.UP]
				var h: float = known[p][0]
				low = minf(low, h)
				high = maxf(high, h)
			if high <= 0.0: continue
			for piece in Geometry2D.clip_polygons(cell, _cut):
				if Geometry2D.is_polygon_clockwise(piece): piece.reverse()
				for k in range(1, piece.size() - 1):
					for p: Vector2 in [piece[0], piece[k], piece[k + 1]]:
						if not known.has(p): known[p] = [_mound(p.x, p.y), _slope(p) if show_meshes else Vector3.UP]
						var at := _on(p, known[p][0])
						faces.append(at)
						if not show_meshes: continue
						st.set_normal(known[p][1])
						st.set_color(TURF)
						st.add_vertex(at)
			# Buried decks stop navigation from baking a floor inside the hollow mound.
			var middle := origin + Vector2.ONE * CELL * 0.5
			if absf(middle.x) < 2.2 and middle.y > $Entrance.position.z - 0.1 - CELL * 0.5: continue
			if Geometry2D.is_point_in_polygon(middle, _cut): continue
			var deck := 1.2
			while deck < low - COVER:
				for k: int in [0, 1, 2, 0, 2, 3]: faces.append(_on(cell[k], deck))
				deck += 1.2
	for heap in _heaps: _heap_patch(heap, st, faces)
	var body := StaticBody3D.new()
	body.name = "Earth"
	var soil := ConcavePolygonShape3D.new()
	soil.backface_collision = true
	soil.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = soil
	body.add_child(collider)
	$Collision.add_child(body)
	if not show_meshes: return
	var mesh := MeshInstance3D.new()
	mesh.name = "Earth"
	mesh.mesh = st.commit()
	mesh.material_override = _soil_material()
	$Visuals.add_child(mesh)
	_earth = mesh


func _slope(p: Vector2) -> Vector3:
	const E := 0.35
	return Vector3(_mound(p.x - E, p.y) - _mound(p.x + E, p.y), E * 2.0, _mound(p.x, p.y - E) - _mound(p.x, p.y + E)).normalized()


func _heap_patch(heap: Vector4, st: SurfaceTool, faces: PackedVector3Array) -> void:
	const RINGS := 5
	const SIDES := 18
	var at := func(ring: int, side: int) -> Vector2:
		var a := TAU * side / SIDES
		return Vector2(heap.x, heap.y) + Vector2(cos(a), sin(a)) * heap.z * ring / RINGS
	for ring in RINGS:
		for side in SIDES:
			var a: Vector2 = at.call(ring, side)
			var b: Vector2 = at.call(ring + 1, side)
			var c: Vector2 = at.call(ring + 1, side + 1)
			var d: Vector2 = at.call(ring, side + 1)
			for p: Vector2 in ([a, b, c] if ring == 0 else [a, b, c, a, c, d]):
				var rough := _lumps.get_noise_2d(p.x * 6.0, p.y * 6.0) * 0.16 if ring > 0 else 0.0
				var point := _on(p, _heap(p) * (1.0 + rough) - 0.02)
				faces.append(point)
				if not show_meshes: continue
				const E := 0.15
				var normal := Vector3(_heap(p - Vector2(E, 0)) - _heap(p + Vector2(E, 0)), E * 2.0, _heap(p - Vector2(0, E)) - _heap(p + Vector2(0, E))).normalized()
				st.set_normal(normal)
				st.set_color(TURF)
				st.add_vertex(point)


## Tint the soil like the ground around it, and swap green growth for dry
## stems on sand and ash. The chunk calls this once the entrance is in place.
func dress_ground(field: WorldField) -> void:
	if _earth == null: return
	const STEPS := 4
	var tints: Array[Color] = []
	var minerals: Array[Color] = []
	for j in STEPS + 1:
		for i in STEPS + 1:
			var at := global_transform * Vector3(-12.0 + 24.0 * i / STEPS, 0, -10.0 + 18.0 * j / STEPS)
			var p := Vector2(at.x, at.z)
			var sample := field.surface(at.x, at.z)
			var soil := field.soil_at(p, sample.biome)
			tints.append(field.ground_tint(p, sample, 0.0, soil))
			minerals.append(soil.channels())
	var arrays := _earth.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	var channels := PackedByteArray()
	for v in vertices:
		var u := clampf((v.x + 12.0) / 24.0, 0.0, 0.999) * STEPS
		var w := clampf((v.z + 10.0) / 18.0, 0.0, 0.999) * STEPS
		var k := int(w) * (STEPS + 1) + int(u)
		var tint := tints[k].lerp(tints[k + 1], fmod(u, 1.0)).lerp(tints[k + STEPS + 1].lerp(tints[k + STEPS + 2], fmod(u, 1.0)), fmod(w, 1.0))
		tint.a = 1.0
		colors.append(tint)
		var mineral := minerals[k].lerp(minerals[k + 1], fmod(u, 1.0)).lerp(minerals[k + STEPS + 1].lerp(minerals[k + STEPS + 2], fmod(u, 1.0)), fmod(w, 1.0))
		for c in 4: channels.append(roundi(clampf(mineral[c], 0.0, 1.0) * 255.0))
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM2] = channels
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	_earth.mesh = mesh
	if ScatterScenery.bare_soil(field, Vector2(global_position.x, global_position.z)):
		for node in _tufts: node.multimesh.mesh = ScatterMeshes.mesh(&"dry_bush_0" if node.name == "DryBush0" else &"dry_tuft_0")


# --- Growth -----------------------------------------------------------------

func _grow() -> void:
	var tall: Array[Transform3D] = []
	var low: Array[Transform3D] = []
	var weeds: Array[Transform3D] = []
	var woody: Array[Transform3D] = []
	for i in 420:
		var p := Vector2(rng.randf_range(-12.0, 12.0), rng.randf_range(-10.0, 8.0))
		var h := _mound(p.x, p.y)
		if h < 0.02 or Geometry2D.is_point_in_polygon(p, _cut) or _near_wall(p, 0.4): continue
		if _fittings.any(func(other: Vector2) -> bool: return other.distance_to(p) < 0.55): continue
		var pose := _planted(p, h, rng.randf_range(0.55, 1.05))
		if i < 26: woody.append(pose)
		elif i % 3 == 0: low.append(pose)
		else: tall.append(pose)
	# A ragged fringe hangs over the walls that hold the soil back.
	for wing in _wings:
		var s := 0.3
		while s < wing.length:
			var p: Vector2 = wing.root + wing.dir * s + wing.out * rng.randf_range(0.32, 0.6)
			if _mound(p.x, p.y) > 0.05: tall.append(_planted(p, _mound(p.x, p.y), rng.randf_range(0.5, 0.9)))
			var foot: Vector2 = wing.root + wing.dir * s - wing.out * rng.randf_range(0.28, 0.42)
			if rng.randf() < 0.55: weeds.append(_planted(foot, _heap(foot), rng.randf_range(0.5, 1.0)))
			s += rng.randf_range(0.3, 0.7)
	for i in 9:
		var p := Vector2(rng.randf_range(-_half, _half), _face - HEADWALL - rng.randf_range(0.2, 0.5))
		tall.append(_planted(p, _mound(p.x, p.y), rng.randf_range(0.5, 0.9)))
	for heap in _heaps:
		for i in 9:
			var p := Vector2(heap.x, heap.y) + Vector2.from_angle(rng.randf() * TAU) * heap.z * rng.randf_range(0.1, 0.9)
			if absf(p.x) < _width_at(p.y): weeds.append(_planted(p, _heap(p) - 0.03, rng.randf_range(0.6, 1.1)))
	_plant(&"tall_grass_0", tall)
	_plant(&"flora_0", low)
	_plant(&"weeds_0", weeds)
	_plant(&"dry_bush_0", woody)


func _near_wall(p: Vector2, margin: float) -> bool:
	if absf(p.x) < _half + 1.3 and absf(p.y - (_face - HEADWALL * 0.5)) < HEADWALL * 0.5 + margin: return true
	return _wings.any(func(wing: Dictionary) -> bool:
		return Geometry2D.get_closest_point_to_segment(p, wing.root, wing.tip).distance_to(p) < WALL * 0.5 + margin * 0.5)


func _planted(p: Vector2, height: float, size: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size), _on(p, height - 0.03))


func _plant(id: StringName, poses: Array[Transform3D]) -> void:
	if poses.is_empty(): return
	var field := MultiMesh.new()
	field.transform_format = MultiMesh.TRANSFORM_3D
	field.mesh = ScatterMeshes.mesh(id)
	field.instance_count = poses.size()
	for i in poses.size(): field.set_instance_transform(i, poses[i])
	var node := MultiMeshInstance3D.new()
	node.name = String(id).to_pascal_case()
	node.multimesh = field
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = 110.0
	$Visuals.add_child(node)
	_tufts.append(node)


static var _soil: ShaderMaterial

static func _soil_material() -> ShaderMaterial:
	if _soil == null:
		_soil = ShaderMaterial.new()
		_soil.shader = preload("res://world/terrain/terrain_v14.gdshader")
		_soil.set_shader_parameter("ground_texture", preload("res://assets/materials/industrial/forest_floor.png"))
	return _soil


func _build_solids() -> void:
	if shape.solids.is_empty(): return
	var body := StaticBody3D.new()
	body.name = "PropSolids"
	for entry: Dictionary in shape.solids:
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = entry.size
		collider.shape = box
		collider.transform = entry.pose
		body.add_child(collider)
	$Collision.add_child(body)
