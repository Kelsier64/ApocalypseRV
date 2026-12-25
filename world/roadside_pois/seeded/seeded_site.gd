extends Node3D
## A small site assembled from its seed. A theme script draws one of three
## layouts; the seed mirrors it, dresses it and picks where the supplies lie.
## The scene keeps the supply, access and enemy markers, and configure() moves
## them, so odds and loot tables stay editable in the scene.
const CAR := preload("res://assets/models/wreck_car/wreck_car.tscn")
const CRATE := preload("res://world/poi_kit/furniture/bunker/cargo_crate.tscn")
const CRATE_STACK := preload("res://world/poi_kit/furniture/bunker/crate_stack.tscn")
## Supplies drop from here onto their surface. The wheel is the tallest roll.
const DROP := 0.6
const STEEL := Color("5d6560")
const DARK := Color("26272a")
const RUBBER := Color("2b2b29")
const RUST := Color("6b4f40")
const RUST_DARK := Color("4c3d34")
const CANVAS := Color("6d6c57")
const SAND := Color("8f8770")
const WOOD := Color("7d6b54")
const CARDBOARD := Color("8a7458")
const GRASS := Color("6b6a45")

@export_range(0, 2) var layout := 0
var rng := RandomNumberGenerator.new()
var kit: BuildingKit
var shape: PropMesh
var mirror := 1.0
var show_meshes := true
var _spots: Array[Dictionary] = []
var _loose_crates: Array[Dictionary] = []
var _clear: Array[Vector2] = []


func configure(site_seed: int, with_meshes: bool) -> void:
	rng.seed = site_seed
	show_meshes = with_meshes
	mirror = -1.0 if rng.randf() < 0.5 else 1.0
	kit = BuildingKit.new(site_seed)
	shape = PropMesh.new()
	BuildingKitMaterials.register(&"rust_sheet", &"corrugated", Color("5c4a40"))
	BuildingKitMaterials.register(&"rust_plate", &"steel", Color("5a4335"))
	_compose()
	_scatter_crates()
	kit.build($Visuals, show_meshes, false)
	kit.build($Collision, false, true)
	if show_meshes and not shape.is_empty():
		var mesh := MeshInstance3D.new()
		mesh.name = "PropMesh"
		mesh.mesh = shape.commit()
		$Visuals.add_child(mesh)
	_build_solids()
	_stock()


## Overridden by each theme.
func _compose() -> void:
	pass


# --- Mirrored coordinates ---------------------------------------------------

func at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x * mirror, y, z)


## tilt is an XYZ Euler rotation, mirrored with the layout.
func pose(x: float, y: float, z: float, yaw := 0.0, tilt := Vector3.ZERO) -> Transform3D:
	var turn := Basis(Vector3.UP, yaw * mirror) * Basis.from_euler(Vector3(tilt.x, tilt.y * mirror, tilt.z * mirror))
	return Transform3D(turn, at(x, y, z))


func rect(x: float, z: float, width: float, depth: float) -> Rect2:
	return Rect2(x if mirror > 0.0 else -x - width, z, width, depth)


func wall(a: Vector2, b: Vector2, height: float, finish: StringName, options := {}) -> void:
	if mirror < 0.0:
		var start := Vector2(-b.x, b.y)
		b = Vector2(-a.x, a.y)
		a = start
		options = options.duplicate()
		options.openings = _flipped(options.get("openings", []), a.distance_to(b))
	kit.wall(a, b, height, finish, options)


func room(area: Rect2, height: float, finish: StringName, sides := {}, options := {}) -> void:
	if mirror < 0.0:
		sides = {
			&"front": _flipped(sides.get(&"front", []), area.size.x),
			&"back": _flipped(sides.get(&"back", []), area.size.x),
			&"left": _flipped(sides.get(&"right", []), area.size.y),
			&"right": _flipped(sides.get(&"left", []), area.size.y),
		}
	kit.room(area, height, finish, sides, options)


static func _flipped(openings: Array, length: float) -> Array:
	return openings.map(func(opening: Dictionary) -> Dictionary:
		var copy := opening.duplicate()
		copy.at = length - float(opening.at)
		return copy)


# --- Pieces -----------------------------------------------------------------

## A kit box placed in a posed object's own space, for vehicles and containers.
func part(body: Transform3D, center: Vector3, size: Vector3, finish: StringName, blocks := true, tilt := Basis.IDENTITY) -> void:
	kit.box(body * center, size, finish, {"basis": body.basis * tilt, "solid": blocks, "hung": true, "embedded": true})


func furnish(scene: PackedScene, x: float, z: float, yaw := 0.0, y := 0.0) -> Node3D:
	var piece: Node3D = scene.instantiate()
	piece.transform = pose(x, y, z, yaw)
	$Furnishings.add_child(piece, true)
	return piece


## A solid that a winch hook may hold on to.
func anchor(size: Vector3, where: Transform3D) -> void:
	shape.solids.append({"size": size, "pose": where, "anchor": true})


func car(where: Transform3D) -> void:
	anchor(Vector3(2.05, 0.58, 4.5), where * Transform3D(Basis.IDENTITY, Vector3(0, 0.78, 0)))
	anchor(Vector3(1.7, 0.85, 2.0), where * Transform3D(Basis.IDENTITY, Vector3(0, 1.47, -0.2)))
	# Every draw happens with or without meshes, so both copies stay in step.
	var tint := Color.from_hsv(rng.randf_range(0.05, 0.6), rng.randf_range(0.08, 0.28), rng.randf_range(0.5, 0.8))
	if not show_meshes: return
	var model: Node3D = CAR.instantiate()
	model.transform = where
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var paint := mesh.material_override as StandardMaterial3D
		if paint == null or paint.resource_name != "RoadsidePaint": continue
		var tinted: StandardMaterial3D = paint.duplicate()
		tinted.albedo_color = tint
		mesh.material_override = tinted
	$Visuals.add_child(model, true)


## Crates thrown about a point. They settle last, clear of supplies and markers.
func crates(x: float, z: float, count: int, spread: float) -> void:
	_loose_crates.append({"at": Vector2(x, z), "count": count, "spread": spread})


## No loose crate may land here, for doorways and ramps.
func keep_clear(points: Array[Vector2]) -> void:
	_clear.append_array(points)


func _scatter_crates() -> void:
	var taken := _clear.duplicate()
	for entry in _spots:
		var ground: Vector3 = entry.floor if entry.floor.is_finite() else entry.at
		taken.append(Vector2(ground.x * mirror, ground.z))
	for marker: Node3D in $EnemySpawns.get_children() + $AccessPoints.get_children() + find_children("BarrelDecoy", "Marker3D", false):
		taken.append(Vector2(marker.position.x * mirror, marker.position.z))
	for group in _loose_crates:
		var placed := 0
		for i in int(group.count) * 8:
			if placed == group.count: break
			var point: Vector2 = group.at + Vector2.from_angle(rng.randf() * TAU) * float(group.spread) * sqrt(rng.randf())
			if taken.any(func(other: Vector2) -> bool: return other.distance_to(point) < 1.15): continue
			taken.append(point)
			placed += 1
			furnish(CRATE, point.x, point.y, rng.randf_range(-PI, PI))


func pallets(x: float, z: float, count: int) -> void:
	for i in count:
		VignetteKit.wood_pallet(shape, pose(x, i * 0.15, z, rng.randf_range(-0.25, 0.25)))
	solid(Vector3(1.2, count * 0.15, 1.0), pose(x, count * 0.075, z))


## A plain collision box for something drawn elsewhere.
func solid(size: Vector3, where: Transform3D) -> void:
	shape.solids.append({"size": size, "pose": where})


func drum(x: float, z: float, fallen := false) -> void:
	var tone := RUST if rng.randf() < 0.5 else Color("4d5a5c")
	VignetteKit.oil_drum(shape, pose(x, 0.29 if fallen else 0.0, z, rng.randf_range(-PI, PI), Vector3(PI * 0.5 if fallen else 0.0, 0, 0)), tone)


func tyres(x: float, z: float, count: int) -> void:
	for i in count:
		var base := at(x + rng.randf_range(-0.06, 0.06), i * 0.22, z + rng.randf_range(-0.06, 0.06))
		shape.prism(0.42, 0.42, 0.21, Transform3D(Basis.IDENTITY, base), RUBBER, 12)
		shape.prism(0.23, 0.23, 0.215, Transform3D(Basis.IDENTITY, base), DARK.darkened(0.4), 10)
	solid(Vector3(0.75, count * 0.22, 0.75), pose(x, count * 0.11, z))


## A heap of sheet and section scrap the player walks around.
func scrap_heap(x: float, z: float, radius: float) -> void:
	shape.prism(radius * 0.95, radius * 0.4, radius * 0.24, pose(x, -0.05, z), RUST_DARK, 11)
	shape.rubble(at(x, radius * 0.1, z), radius * 0.95, 26, RUST, rng, 0.5)
	for i in 12:
		var lean := Vector3(rng.randf_range(-0.7, 0.7), 0, rng.randf_range(-0.6, 0.6))
		var away := Vector2.from_angle(rng.randf() * TAU) * radius * 0.7 * sqrt(rng.randf())
		var spot_pose := pose(x + away.x, radius * (0.48 - away.length() / radius * 0.35), z + away.y, rng.randf_range(-PI, PI), lean)
		if i % 3 == 0:
			var reach := spot_pose.basis.x * rng.randf_range(0.5, 1.0)
			shape.limb(spot_pose.origin - reach, spot_pose.origin + reach, 0.05, 0.05, STEEL if i % 2 else RUST, 7)
		else:
			shape.jagged(Vector3(rng.randf_range(0.5, 1.2), 0.035, rng.randf_range(0.4, 0.8)), spot_pose, [STEEL, RUST, Color("6d7370")][i % 3], rng, 0.1)
	shape.prism(0.4, 0.4, 0.2, pose(x + radius * 0.55, radius * 0.22, z + radius * 0.35, 0.0, Vector3(0.5, 0, 0.3)), RUBBER, 12)
	solid(Vector3(radius * 1.35, radius * 0.5, radius * 1.35), pose(x, radius * 0.25, z))


## A walkable plate from the ground up to a raised floor edge.
func ramp(body: Transform3D, foot: Vector3, head: Vector3, width: float, finish: StringName) -> void:
	var run := head - foot
	var tilt := Basis(Vector3.RIGHT, atan2(-run.y, run.z))
	part(body, (foot + head) * 0.5 - tilt.y * 0.03, Vector3(width, 0.06, run.length()), finish, true, tilt)


## Closed steel body on its own floor, length along local Z, open at +Z.
## doors holds one angle per leaf; an omitted leaf has been torn off.
func freight_body(body: Transform3D, length: float, height: float, finish: StringName, doors := {}, skip_roof := Vector2.ZERO) -> void:
	const HALF := 1.22
	const SKIN := 0.06
	var end := length * 0.5
	part(body, Vector3(0, 0.07, 0), Vector3(HALF * 2.0, 0.14, length), &"wood")
	for side: float in [-1.0, 1.0]:
		part(body, Vector3(side * (HALF - SKIN * 0.5), height * 0.5 + 0.07, 0), Vector3(SKIN, height - 0.14, length), finish)
		for z: float in [-end + 0.07, end - 0.07]:
			part(body, Vector3(side * (HALF - 0.05), height * 0.5, z), Vector3(0.14, height + 0.03, 0.17), &"trim", false)
		part(body, Vector3(side * (HALF - 0.04), height - 0.03, 0), Vector3(0.13, 0.12, length - 0.02), &"trim", false)
	part(body, Vector3(0, (height - SKIN) * 0.5 + 0.07, -end + SKIN * 0.5), Vector3((HALF - SKIN) * 2.0, height - SKIN - 0.14, SKIN), finish)
	# A torn roof leaves the stretch between skip_roof.x and skip_roof.y open.
	for span: Vector2 in ([Vector2(-end, end)] if skip_roof == Vector2.ZERO else [Vector2(-end, skip_roof.x), Vector2(skip_roof.y, end)]):
		part(body, Vector3(0, height - SKIN * 0.5, (span.x + span.y) * 0.5), Vector3((HALF - SKIN) * 2.0, SKIN, span.y - span.x), finish)
	# Pressed ribs, and rust that has eaten through the paint along the sills.
	var ribs := roundi(length / 0.42)
	for side: float in [-1.0, 1.0]:
		for i in range(1, ribs):
			part(body, Vector3(side * (HALF + 0.012), height * 0.5, -end + length * i / ribs), Vector3(0.05, height - 0.32, 0.16), finish, false)
		# Plates start and end under a rib, so their edges never meet its sides.
		var quarter := ribs / 4
		for i in 4:
			var first := maxi(1, i * quarter + rng.randi_range(0, quarter - 3))
			var pitches := rng.randi_range(1, 2)
			var tall := rng.randf_range(0.2, 0.75)
			part(body, Vector3(side * (HALF + 0.03), 0.1 + tall * 0.5, -end + length * (first + pitches * 0.5) / ribs), Vector3(0.05, tall, length * pitches / ribs), &"rust_plate", false)
	for i in range(1, ribs):
		var z := -end + length * i / ribs
		if skip_roof != Vector2.ZERO and z > skip_roof.x - 0.1 and z < skip_roof.y + 0.1: continue
		part(body, Vector3(0, height + 0.012, z), Vector3(HALF * 2.0 - 0.3, 0.05, 0.12), finish, false)
	for side: float in [-1.0, 1.0]:
		if not doors.has(side): continue
		var swing := Basis(Vector3.UP, side * float(doors[side]))
		var hinge := Vector3(side * HALF, height * 0.5, end)
		part(body, hinge + swing * Vector3(-side * 0.6, 0, 0.03), Vector3(1.18, height - 0.1, SKIN), finish, true, swing)
		for rod: float in [0.35, 0.85]:
			part(body, hinge + swing * Vector3(-side * rod, 0, 0.08), Vector3(0.04, height - 0.2, 0.04), &"trim", false, swing)


func container(where: Transform3D, finish: StringName, doors := {}) -> void:
	freight_body(where, 6.06, 2.59, finish, doors)
	if doors.is_empty() or doors.values().any(func(angle: float) -> bool: return angle > 1.0):
		ramp(where, Vector3(0, 0.0, 3.75), Vector3(0, 0.14, 3.02), 1.9, &"steel")


func wheel(body: Transform3D, center: Vector3, radius := 0.5) -> void:
	shape.limb(body * (center - Vector3.RIGHT * 0.14), body * (center + Vector3.RIGHT * 0.14), radius, radius, RUBBER, 12, DARK)
	shape.limb(body * (center - Vector3.RIGHT * 0.15), body * (center + Vector3.RIGHT * 0.15), radius * 0.55, radius * 0.55, STEEL, 8, RUST_DARK)


## Cab-over tractor unit facing local -Z, its fifth wheel over the rear axle.
func truck_cab(body: Transform3D, tone: Color) -> void:
	shape.box(Vector3(0.9, 0.28, 5.0), body * Transform3D(Basis.IDENTITY, Vector3(0, 0.82, 0.2)), DARK)
	var corner := func(x: float, y: float, z: float) -> Vector3: return body * Vector3(x, y, z)
	var lower: Array[Vector3] = []
	var upper: Array[Vector3] = []
	for i in 8:
		var x := 1.2 if i & 1 else -1.2
		var top := bool(i & 2)
		var back := bool(i & 4)
		lower.append(corner.call(x, 1.85 if top else 0.62, -0.35 if back else -2.35))
		upper.append(corner.call(x * (0.93 if top else 1.0), 3.0 if top else 1.85, -0.35 if back else (-2.05 if top else -2.35)))
	shape.hull(lower, tone)
	shape.hull(upper, tone.darkened(0.05))
	# Windscreen and side glass sit proud of the shell.
	var lean := Basis(Vector3.RIGHT, 0.255)
	shape.box(Vector3(2.05, 0.8, 0.04), body * Transform3D(lean, Vector3(0, 2.4, -2.225)), DARK)
	for side: float in [-1.0, 1.0]:
		shape.box(Vector3(0.05, 0.62, 0.95), body * Transform3D(Basis(Vector3.BACK, side * 0.073), Vector3(side * 1.165, 2.35, -1.45)), DARK)
		shape.box(Vector3(0.03, 1.9, 0.03), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.215, 1.75, -0.85)), DARK)
		shape.box(Vector3(0.12, 0.42, 0.2), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.42, 2.3, -2.2)), DARK)
		shape.box(Vector3(0.4, 0.2, 0.05), body * Transform3D(Basis.IDENTITY, Vector3(side * 0.85, 0.95, -2.37)), Color("8c9088"))
		shape.box(Vector3(0.55, 0.5, 1.1), body * Transform3D(Basis.IDENTITY, Vector3(side * 0.85, 0.72, 0.45)), STEEL)
		wheel(body, Vector3(side * 1.05, 0.5, -1.55))
		wheel(body, Vector3(side * 1.02, 0.5, 1.75))
	shape.box(Vector3(1.5, 0.55, 0.05), body * Transform3D(Basis.IDENTITY, Vector3(0, 1.35, -2.37)), DARK)
	shape.box(Vector3(2.45, 0.34, 0.25), body * Transform3D(Basis.IDENTITY, Vector3(0, 0.6, -2.4)), STEEL)
	for slat in 4:
		shape.box(Vector3(1.4, 0.035, 0.03), body * Transform3D(Basis.IDENTITY, Vector3(0, 1.17 + slat * 0.12, -2.405)), STEEL)
	shape.box(Vector3(2.2, 0.09, 0.34), body * Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0, 2.94, -2.2)), tone.darkened(0.25))
	shape.limb(body * Vector3(1.0, 0.9, -0.2), body * Vector3(1.0, 3.25, -0.2), 0.07, 0.07, RUST, 8, DARK)
	for side: float in [-1.0, 1.0]:
		shape.box(Vector3(0.05, 0.05, 0.2), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.225, 1.7, -1.0)), DARK)
		shape.box(Vector3(0.22, 0.06, 0.7), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.12, 0.6, -0.6)), STEEL)
		shape.box(Vector3(0.05, 0.3, 1.25), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.21, 1.12, -1.55)), DARK)
		shape.box(Vector3(0.03, 0.5, 0.45), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.21, 0.9, -0.7)), RUST)
	shape.box(Vector3(0.95, 0.1, 1.0), body * Transform3D(Basis.IDENTITY, Vector3(0, 1.02, 1.6)), DARK)
	anchor(Vector3(2.4, 2.6, 2.1), body * Transform3D(Basis.IDENTITY, Vector3(0, 1.7, -1.35)))
	anchor(Vector3(2.3, 0.75, 2.9), body * Transform3D(Basis.IDENTITY, Vector3(0, 0.65, 1.2)))


## Running gear for a trailer whose floor sits at `deck`, length along Z.
func trailer_gear(body: Transform3D, length: float, deck: float) -> void:
	for side: float in [-0.45, 0.45]:
		shape.box(Vector3(0.14, 0.24, length - 0.4), body * Transform3D(Basis.IDENTITY, Vector3(side, deck - 0.12, 0)), DARK)
	for z: float in [length * 0.5 - 1.1, length * 0.5 - 2.25]:
		for side: float in [-1.0, 1.0]: wheel(body, Vector3(side * 1.0, 0.5, z))
	for side: float in [-0.75, 0.75]:
		shape.box(Vector3(0.12, deck - 0.02, 0.12), body * Transform3D(Basis.IDENTITY, Vector3(side, (deck - 0.02) * 0.5, -length * 0.5 + 2.2)), STEEL)
		shape.box(Vector3(0.5, 0.45, 0.03), body * Transform3D(Basis.IDENTITY, Vector3(side * 1.33, 0.45, length * 0.5 - 0.42)), RUBBER)
	shape.box(Vector3(2.2, 0.12, 0.1), body * Transform3D(Basis.IDENTITY, Vector3(0, 0.55, length * 0.5 - 0.12)), STEEL)
	anchor(Vector3(2.3, deck - 0.05, 2.4), body * Transform3D(Basis.IDENTITY, Vector3(0, deck * 0.5, length * 0.5 - 1.65)))


## Precast fence between two points; panels fall, lean or go missing by seed.
func fence(from: Vector2, to: Vector2, height := 2.0) -> void:
	var count := maxi(1, roundi(from.distance_to(to) / 2.4))
	var step := (to - from) / count
	var yaw := atan2(-step.y, step.x)
	var gap := rng.randi_range(0, count * 2)
	for i in count + 1:
		var p := from + step * i
		kit.box(at(p.x, height * 0.5 + 0.08, p.y), Vector3(0.16, height + 0.16, 0.16), &"concrete", {"solid": true, "basis": pose(0, 0, 0, yaw).basis, "embedded": true})
		if i == count: break
		var middle := p + step * 0.5
		if i == gap:
			kit.box(at(middle.x, 0.05, middle.y + 1.1), Vector3(step.length() - 0.25, 0.07, height - 0.1), &"concrete", {"basis": pose(0, 0, 0, yaw + 0.12).basis, "embedded": true})
			continue
		kit.box(at(middle.x, height * 0.5, middle.y), Vector3(step.length() - 0.1, height, 0.08), &"slab", {"solid": true, "basis": pose(0, 0, 0, yaw).basis, "embedded": true})
		for strand: float in [0.24, 0.42]:
			shape.wire(at(p.x, height + strand, p.y), at(p.x + step.x, height + strand, p.y + step.y), rng.randf_range(0.02, 0.09), 0.018, RUST, 4)


## Dry growth around anything that has stood for years; nothing to bump into.
func weeds(x: float, z: float, radius: float, count: int) -> void:
	for i in count:
		var away := Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())
		_tuft(at(x + away.x, 0, z + away.y))


func weed_line(from: Vector2, to: Vector2, per_metre := 1.6) -> void:
	for i in roundi(from.distance_to(to) * per_metre):
		var p := from.lerp(to, rng.randf())
		_tuft(at(p.x + rng.randf_range(-0.12, 0.12), 0, p.y + rng.randf_range(-0.12, 0.12)))


func _tuft(root: Vector3) -> void:
	if absf(root.x) > 13.4 or root.z < -10.4 or root.z > 8.4: return
	var tone := GRASS.lerp(Color("8a7d55"), rng.randf()).darkened(rng.randf_range(0.0, 0.2))
	var tall := rng.randf_range(0.22, 0.62)
	for blade in 5:
		var angle := rng.randf() * TAU
		var side := Vector3(cos(angle), 0, sin(angle)) * 0.035
		var lean := Vector3(rng.randf_range(-0.2, 0.2), tall * rng.randf_range(0.6, 1.0), rng.randf_range(-0.2, 0.2))
		var face := side.cross(lean).normalized()
		shape.tri(root - side, root + side, root + lean, face, tone)
		shape.tri(root - side, root + side, root + lean, -face, tone)


## Flattened cartons, boards and paper on a floor at height y.
func litter(x: float, z: float, radius: float, count: int, y := 0.0) -> void:
	for i in count:
		var away := Vector2.from_angle(rng.randf() * TAU) * radius * sqrt(rng.randf())
		var where := pose(x + away.x, y + 0.015 + i * 0.002, z + away.y, rng.randf_range(-PI, PI))
		match rng.randi_range(0, 3):
			0: shape.box(Vector3(0.6, 0.016, 0.45), where, CARDBOARD.darkened(rng.randf_range(0.0, 0.3)))
			1: shape.box(Vector3(0.21, 0.01, 0.3), where, Color("a5a294").darkened(rng.randf_range(0.0, 0.3)))
			2: shape.box(Vector3(rng.randf_range(0.5, 1.1), 0.03, 0.11), where, WOOD.darkened(0.2))
			3: shape.prism(0.045, 0.045, 0.11, where * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.03, 0)), RUST, 7)


func stain(x: float, z: float, radius: float, y := 0.0) -> void:
	for i in 3:
		var size := radius * rng.randf_range(0.45, 1.0)
		shape.prism(size, size * 0.96, 0.012 + i * 0.004, pose(x + rng.randf_range(-0.5, 0.5) * radius, y, z + rng.randf_range(-0.5, 0.5) * radius, rng.randf() * TAU), Color("33332f"), 11)


## Goods still stacked against the closed end of a freight body.
func cartons(body: Transform3D, z: float, floor_height: float) -> void:
	var tallest := 0.0
	for column in 3:
		var y := floor_height
		for row in rng.randi_range(1, 3):
			var size := Vector3(rng.randf_range(0.6, 0.72), rng.randf_range(0.4, 0.62), rng.randf_range(0.6, 0.85))
			shape.box(size, body * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.08, 0.08)), Vector3((column - 1) * 0.75, y + size.y * 0.5, z)), CARDBOARD.darkened(rng.randf_range(0.0, 0.3)))
			shape.box(Vector3(size.x * 0.96, 0.008, 0.07), body * Transform3D(Basis.IDENTITY, Vector3((column - 1) * 0.75, y + size.y + 0.003, z)), Color("9a8a68"))
			y += size.y
		tallest = maxf(tallest, y - floor_height)
	solid(Vector3(2.25, tallest, 0.85), body * Transform3D(Basis.IDENTITY, Vector3(0, floor_height + tallest * 0.5, z)))


## Three courses of bags along a line, with a softly uneven top.
func sandbags(from: Vector2, to: Vector2, courses := 3, base := 0.0) -> void:
	var run := to - from
	var yaw := atan2(-run.y, run.x)
	var count := maxi(1, roundi(run.length() / 0.62))
	for course in courses:
		var slip := 0.5 if course % 2 else 0.0
		for i in count + (0 if course % 2 == 0 else -1):
			var p := from + run * ((i + 0.5 + slip) / count)
			shape.jagged(Vector3(0.64, 0.27, 0.42), pose(p.x, base + 0.12 + course * 0.235, p.y, yaw + rng.randf_range(-0.07, 0.07)), SAND.darkened(rng.randf_range(0.0, 0.16)), rng, 0.05)
	var middle := (from + to) * 0.5
	solid(Vector3(run.length(), courses * 0.235 + 0.04, 0.44), pose(middle.x, base + courses * 0.12, middle.y, yaw))


# --- Supplies ---------------------------------------------------------------

## A place where a supply may lie. floor_at marks clear ground beside it for a
## roll too bulky for the surface itself.
func spot(x: float, y: float, z: float, floor_at := Vector3.INF) -> void:
	_spots.append({"at": at(x, y + DROP, z), "floor": at(floor_at.x, floor_at.y, floor_at.z) if floor_at.is_finite() else Vector3.INF})


func _stock() -> void:
	# Points that can hold bulky salvage go to the guaranteed draws first.
	var order: Array[Dictionary] = []
	for wants_floor: bool in [true, false]:
		var group := _spots.filter(func(entry: Dictionary) -> bool: return entry.floor.is_finite() == wants_floor)
		for i in range(group.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var swap: Dictionary = group[i]
			group[i] = group[j]
			group[j] = swap
		order.append_array(group)
	var points := $LootSpawns.get_children()
	var guaranteed := order.slice(0, 2)
	var rest := order.slice(2)
	if order.size() < points.size():
		push_error("%s layout %d offers %d supply spots for %d draws" % [name, layout, order.size(), points.size()])
		return
	for index in points.size():
		var point := points[index] as PoiLootPoint
		var entry: Dictionary = guaranteed[index] if index < 2 else rest.pop_at(rng.randi_range(0, rest.size() - 1))
		var turn := Basis(Vector3.UP, rng.randf_range(-PI, PI))
		point.transform = Transform3D(turn, entry.at)
		point.large_salvage_floor_offset = turn.inverse() * (entry.floor - entry.at) if entry.floor.is_finite() else Vector3.INF


func enemies(points: Array[Vector2]) -> void:
	var markers := $EnemySpawns.get_children()
	for i in markers.size(): markers[i].position = at(points[i].x, 0.2, points[i].y)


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
		if entry.get("anchor", false): collider.add_to_group("winch_anchor")
		body.add_child(collider)
	$Collision.add_child(body)
