extends "res://world/roadside_pois/seeded/seeded_site.gd"
## Army stop: a gated search yard, a sandbagged post, or a covered search lane.
const TABLE := preload("res://world/poi_kit/furniture/bunker/utility_table.tscn")
const DESK := preload("res://world/poi_kit/furniture/bunker/desk_station.tscn")
const CHAIR := preload("res://world/poi_kit/furniture/bunker/steel_chair.tscn")
const COT := preload("res://world/poi_kit/furniture/bunker/camp_cot.tscn")
const LUGGAGE := preload("res://world/poi_kit/furniture/bunker/luggage.tscn")
const RATIONS := preload("res://world/poi_kit/furniture/bunker/ration_stack.tscn")
const GENERATOR := preload("res://world/poi_kit/furniture/bunker/standby_generator.tscn")
const LOCKER := preload("res://world/poi_kit/furniture/bunker/locker_graybox.tscn")


func _compose() -> void:
	BuildingKitMaterials.register(&"army_red", &"paint", Color("6e3f37"))
	match layout:
		0: _gate()
		1: _strongpoint()
		2: _search_lane()


func _jersey(x: float, z: float, yaw := 0.0) -> void:
	VignetteKit.jersey_barrier(shape, pose(x, 0, z, yaw + rng.randf_range(-0.1, 0.1)))


func _cones(x: float, z: float, count: int) -> void:
	for i in count:
		var down := rng.randf() < 0.35
		VignetteKit.traffic_cone(shape, pose(x + rng.randf_range(-1.6, 1.6), 0.14 if down else 0.0, z + rng.randf_range(-0.6, 0.6), rng.randf_range(-PI, PI), Vector3(1.5 if down else 0.0, 0, 0)))


## Barrier arm on its pivot; it was left raised or was driven through.
func _boom(x: float, z: float, length: float) -> void:
	shape.block(Vector3(0.34, 1.1, 0.34), at(x, 0, z), Color("6c6a5a"), true)
	var snapped_off := rng.randf() < 0.5
	var arm := pose(x, 1.05, z + 0.24, 0, Vector3(0, 0, rng.randf_range(-0.14, -0.05) if snapped_off else -1.15))
	var reach := length * (0.35 if snapped_off else 1.0)
	var bands := maxi(2, roundi(reach / 0.6))
	for i in bands:
		var offset := -mirror * reach * (i + 0.5) / bands
		shape.box(Vector3(reach / bands, 0.13, 0.07), arm * Transform3D(Basis.IDENTITY, Vector3(offset, 0, 0)), Color("b8b6a9") if i % 2 else Color("8a3f33"))
	if snapped_off:
		for i in 5:
			shape.box(Vector3(0.6, 0.12, 0.07), pose(x - 3.0, 0.07, z + 1.0, 0.5) * Transform3D(Basis.IDENTITY, Vector3((i - 2) * 0.6, 0, 0)), Color("b8b6a9") if i % 2 else Color("8a3f33"))


func _light_mast(x: float, z: float) -> void:
	kit.column(Vector2(x * mirror, z), 0.0, 5.6, &"steel", {"size": 0.14})
	for side: float in [-0.35, 0.35]:
		kit.box(at(x + side, 5.55, z + 0.2), Vector3(0.5, 0.36, 0.22), &"trim", {"hung": true, "basis": Basis(Vector3.RIGHT, 0.4)})
		shape.box(Vector3(0.42, 0.28, 0.02), Transform3D(Basis(Vector3.RIGHT, 0.4), at(x + side, 5.55, z + 0.2)) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.12)), Color("a9aca2"))
	shape.block(Vector3(0.3, 0.45, 0.16), at(x, 1.1, z + 0.14), STEEL)
	weeds(x, z, 0.7, 6)


## Blank octagon on a leaning pole: the shape alone says stop.
func _stop_sign(x: float, z: float) -> void:
	var pole := pose(x, 0, z, rng.randf_range(-0.25, 0.25), Vector3(rng.randf_range(-0.08, 0.04), 0, rng.randf_range(-0.12, 0.12)))
	shape.box(Vector3(0.07, 2.5, 0.07), pole * Transform3D(Basis.IDENTITY, Vector3(0, 1.25, 0)), STEEL)
	solid(Vector3(0.12, 2.5, 0.12), pole * Transform3D(Basis.IDENTITY, Vector3(0, 1.25, 0)))
	var face := pole * Transform3D(Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, PI / 8.0), Vector3(0, 2.25, 0.04))
	shape.prism(0.42, 0.42, 0.02, face, Color("a8a598"), 8)
	shape.prism(0.37, 0.37, 0.026, face, Color("7d3d33"), 8, Color("7d3d33"))


## Coiled wire laid along a line, crushed flat in places.
func _razor_coil(from: Vector2, to: Vector2) -> void:
	var turns := roundi(from.distance_to(to) / 0.24)
	var along := (to - from).normalized()
	var last := Vector3.INF
	var squash := 1.0
	for i in turns * 7 + 1:
		var t := float(i) / (turns * 7)
		if i % 21 == 0: squash = rng.randf_range(0.7, 1.05)
		var p := from.lerp(to, t)
		var swing := cos(i * TAU / 7.0) * 0.36
		var point := at(p.x - along.y * swing, 0.37 * squash + sin(i * TAU / 7.0) * 0.36 * squash, p.y + along.x * swing)
		if last.is_finite(): shape.beam(last, point, 0.018, 0.018, STEEL)
		last = point


## Ridge tent with an open front, length along Z.
func _tent(x: float, z: float, width: float, depth: float, wall_height: float, ridge: float) -> void:
	var slope := atan2(ridge - wall_height, width * 0.5)
	var span := sqrt(pow(ridge - wall_height, 2) + pow(width * 0.5, 2))
	for side: float in [-1.0, 1.0]:
		var pitch := pose(x + side * width * 0.25, (ridge + wall_height) * 0.5, z, 0, Vector3(0, 0, -side * slope))
		shape.box(Vector3(span + 0.12, 0.05, depth + 0.3), pitch, CANVAS, true)
		shape.box(Vector3(0.05, wall_height, depth), pose(x + side * width * 0.5, wall_height * 0.5, z), CANVAS.darkened(0.12), true)
		for end: float in [-0.5, 0.5]:
			shape.beam(at(x + side * width * 0.5, wall_height, z + end * depth), at(x + side * (width * 0.5 + 0.9), 0.0, z + end * depth), 0.025, 0.025, SAND)
	for end: float in [-0.5, 0.5]:
		shape.block(Vector3(0.09, ridge, 0.09), at(x, 0, z + end * depth), WOOD, true)
	shape.box(Vector3(width, wall_height, 0.05), pose(x, wall_height * 0.5, z - depth * 0.5), CANVAS.darkened(0.12), true)
	# One door flap tied back, the other hanging loose.
	for side: float in [-1.0, 1.0]:
		shape.box(Vector3(width * 0.2, wall_height, 0.03), pose(x + side * width * 0.41, wall_height * 0.5, z + depth * 0.5 + 0.03, side * -0.25), CANVAS.darkened(0.06))
	weed_line(Vector2(x - width * 0.55, z - depth * 0.5), Vector2(x - width * 0.55, z + depth * 0.5))
	weed_line(Vector2(x - width * 0.5, z - depth * 0.55), Vector2(x + width * 0.5, z - depth * 0.55))
	litter(x, z, minf(width, depth) * 0.4, 6)
	var peak := at(x, ridge, z - depth * 0.5)
	shape.tri(at(x - width * 0.5, wall_height, z - depth * 0.5), at(x + width * 0.5, wall_height, z - depth * 0.5), peak, Vector3.FORWARD, CANVAS.darkened(0.12))
	shape.tri(at(x - width * 0.5, wall_height, z - depth * 0.5 + 0.02), at(x + width * 0.5, wall_height, z - depth * 0.5 + 0.02), peak + Vector3.BACK * 0.02, Vector3.BACK, CANVAS.darkened(0.2))


func _gate() -> void:
	# Booth beside the lane.
	const HIGH := 2.7
	var booth := rect(2.0, -2.2, 3.0, 2.8)
	kit.slab(booth, 0.02, &"slab", {"thickness": 0.12})
	room(booth, HIGH, &"concrete", {
		&"front": [BuildingKit.window(1.5, Vector2(2.0, 1.1), 1.0, &"broken" if rng.randf() < 0.5 else &"intact")],
		&"left": [BuildingKit.window(1.4, Vector2(1.6, 1.1), 1.0, &"broken")],
		&"back": [BuildingKit.door(1.5, Vector2(1.5, 2.2))],
	}, {"plinth": &"concrete"})
	kit.band(Vector2(booth.position.x, booth.end.y), Vector2(booth.end.x, booth.end.y), 0.5, 0.28, &"army_red", {"corner": &"cover"})
	part(pose(3.5, 0.95, 0.72), Vector3.ZERO, Vector3(2.2, 0.06, 0.34), &"steel", false)
	kit.roof(booth, HIGH + 0.2, &"slab", {"overhang": 0.45})
	furnish(TABLE, 2.65, -0.3, PI * 0.5)
	furnish(CHAIR, 3.6, -0.6, -PI * 0.5 + rng.randf_range(-0.5, 0.5))
	_boom(1.4, 0.2, 5.6)
	fence(Vector2(-13.2, -0.8), Vector2(-4.6, -0.8))
	fence(Vector2(5.3, -0.8), Vector2(13.2, -0.8))
	for row: Vector2 in [Vector2(-4.4, 2.9), Vector2(-0.6, 5.4), Vector2(-4.4, 7.7)]: _jersey(row.x, row.y)
	_jersey(3.6, 2.9, 0.15)
	_cones(0.4, 7.6, 4)
	# Search yard behind the gate.
	_tent(-6.6, -6.4, 4.6, 4.4, 1.9, 2.9)
	furnish(TABLE, -7.8, -7.0, PI * 0.5)
	furnish(TABLE, -5.4, -6.3, -PI * 0.5)
	furnish(LUGGAGE, -4.0, -3.2, rng.randf_range(-PI, PI))
	furnish(LUGGAGE, -2.7, -3.9, rng.randf_range(-PI, PI))
	for i in rng.randi_range(1, 2): car(pose(6.6 + i * 3.7, 0, -5.8, rng.randf_range(-0.22, 0.22)))
	_light_mast(1.0, -8.8)
	furnish(GENERATOR, 2.4, -8.8)
	if rng.randf() < 0.6: furnish(CRATE_STACK, -10.4, -4.0, PI * 0.5)
	else: tyres(-10.4, -4.0, 4)
	_stop_sign(-5.6, 0.6)
	_razor_coil(Vector2(-12.6, 0.5), Vector2(-7.6, 0.5))
	_razor_coil(Vector2(6.4, 0.4), Vector2(11.8, 0.4))
	litter(3.4, -0.8, 1.0, 5, 0.02)
	litter(-2.0, -4.6, 2.8, 9)
	stain(7.0, -3.2, 0.7)
	weed_line(Vector2(5.4, -1.1), Vector2(13.0, -1.1))
	weed_line(Vector2(-13.0, -1.1), Vector2(-4.8, -1.1))
	weeds(8.6, -7.0, 3.2, 26)
	weeds(-3.0, 5.2, 4.0, 14)
	spot(2.65, 0.86, -0.3)
	spot(-7.8, 0.86, -7.2)
	spot(-5.4, 0.86, -6.1)
	spot(-3.4, 0.0, -4.8)
	spot(4.4, 0.0, -5.6)
	spot(-11.2, 0.0, -6.8)
	enemies([Vector2(-10, 2), Vector2(0, -5), Vector2(10, 2)])


func _strongpoint() -> void:
	# Watch platform over a sandbag parapet.
	const DECK := 2.7
	var deck := rect(4.6, -7.0, 3.4, 3.4)
	kit.slab(deck, DECK, &"wood", {"thickness": 0.14})
	for x: float in [4.75, 7.85]:
		for z: float in [-6.85, -3.75]:
			kit.column(Vector2(x * mirror, z), 0.0, DECK - 0.14, &"wood", {"size": 0.2})
			kit.column(Vector2(x * mirror, z), DECK, 2.2, &"wood", {"size": 0.12})
	kit.slab(deck.grow(0.35), DECK + 2.26, &"corrugated", {"thickness": 0.06})
	for x: float in [4.75, 7.85]:
		kit.beam(at(x, 0.2, -6.8), at(x, DECK - 0.2, -3.8), Vector2(0.06, 0.12), &"wood")
	var flight := BuildingKit.STEP_RUN * ceili(DECK / BuildingKit.STEP_RISE)
	kit.stairs(Vector2(5.8 * mirror, -3.6 + flight), 0.0, 0.0, 1.6, DECK, &"wood")
	sandbags(Vector2(4.8, -6.75), Vector2(7.8, -6.75), 3, DECK)
	sandbags(Vector2(7.75, -6.5), Vector2(7.75, -3.9), 3, DECK)
	sandbags(Vector2(6.8, -3.85), Vector2(7.6, -3.85), 3, DECK)
	furnish(CRATE_STACK, 7.2, -5.8, PI * 0.5)
	# Firing positions face the road.
	for nest: Vector2 in [Vector2(-7.2, 3.2), Vector2(9.2, 3.0)]:
		sandbags(nest + Vector2(-1.7, 1.2), nest + Vector2(1.7, 1.2), 4)
		sandbags(nest + Vector2(-1.75, 0.9), nest + Vector2(-1.75, -0.9), 4)
		sandbags(nest + Vector2(1.75, 0.9), nest + Vector2(1.75, -0.9), rng.randi_range(2, 4))
	for x: float in [-2.8, 1.0]: _jersey(x, 4.6 + rng.randf_range(-0.6, 0.6))
	_tent(-6.2, -5.4, 5.0, 5.0, 1.9, 3.0)
	furnish(COT, -7.1, -7.0)
	furnish(TABLE, -4.3, -5.6, -PI * 0.5)
	furnish(RATIONS, -4.4, -7.3)
	furnish(GENERATOR, -1.6, -7.6, rng.randf_range(-0.3, 0.3))
	_light_mast(0.6, -8.2)
	shape.wire(at(0.6, 5.0, -8.2), at(-6.2, 3.0, -7.8), 0.4, 0.03, DARK)
	if rng.randf() < 0.55: car(pose(-11.2, 0, -3.6, rng.randf_range(-0.4, 0.4)))
	else: fence(Vector2(-12.8, -0.6), Vector2(-9.8, -0.6))
	drum(10.8, -4.2)
	drum(11.5, -4.6, true)
	_stop_sign(3.2, 5.0)
	_razor_coil(Vector2(-5.0, 5.6), Vector2(-0.8, 5.9))
	for i in 7: shape.jagged(Vector3(0.64, 0.25, 0.42), pose(-4.6 + rng.randf_range(-0.8, 0.8), 0.1, 2.8 + rng.randf_range(-0.8, 0.8), rng.randf_range(-PI, PI)), SAND.darkened(0.12), rng, 0.08)
	litter(6.0, -1.0, 2.4, 8)
	litter(-7.0, 2.6, 1.3, 5)
	weeds(6.4, -5.2, 2.4, 18)
	weeds(-1.0, -6.6, 2.4, 16)
	weeds(-7.2, 4.8, 2.0, 12)
	weeds(9.2, 4.6, 2.0, 12)
	spot(6.3, DECK, -5.4)
	spot(-4.3, 0.86, -5.8)
	spot(-7.2, 0.0, 2.9)
	spot(9.2, 0.0, 2.8)
	spot(-6.4, 0.0, -4.4)
	spot(2.6, 0.0, -5.6)
	enemies([Vector2(-10, 0.5), Vector2(0, 1), Vector2(11.6, 0)])


func _search_lane() -> void:
	# A roof over two lanes and the island between them.
	const HIGH := 4.0
	var cover := rect(-9.0, -8.0, 9.6, 7.6)
	for x: float in [-8.7, -4.2, 0.3]:
		for z: float in [-7.6, -0.8]:
			kit.column(Vector2(x * mirror, z), 0.0, HIGH, &"steel", {"size": 0.2})
	for z: float in [-7.6, -0.8]:
		kit.beam(at(-8.9, HIGH - 0.14, z), at(0.5, HIGH - 0.14, z), Vector2(0.16, 0.26), &"trim", {"solid": true})
	kit.roof(cover, HIGH + 0.11, &"corrugated", {"thickness": 0.12, "overhang": 0.3})
	kit.slab(rect(-4.8, -7.2, 1.2, 6.0), 0.16, &"concrete", {"thickness": 0.24})
	furnish(TABLE, -4.2, -5.9, PI * 0.5, 0.16)
	furnish(TABLE, -4.2, -2.6, PI * 0.5, 0.16)
	car(pose(-6.8 if rng.randf() < 0.5 else -1.6, 0, -4.4, rng.randf_range(-0.06, 0.06)))
	for i in rng.randi_range(2, 3):
		furnish(LUGGAGE, -7.6 + i * 2.6, 0.6 + rng.randf_range(-0.2, 0.5), rng.randf_range(-PI, PI))
	_boom(1.3, 0.3, 4.2)
	# Site office in a steel cabin.
	var office := rect(4.2, -6.6, 6.6, 2.9)
	kit.slab(office, 0.02, &"wood", {"thickness": 0.12})
	room(office, 2.6, &"corrugated", {
		&"front": [BuildingKit.door(1.4, Vector2(1.6, 2.2)), BuildingKit.window(4.4, Vector2(1.8, 1.0), 1.0, &"broken")],
		&"right": [BuildingKit.window(1.45, Vector2(0.9, 0.8), 1.2)],
	}, {"thickness": 0.12})
	kit.roof(office, 2.72, &"corrugated", {"thickness": 0.12, "overhang": 0.08})
	furnish(DESK, 8.4, -5.8)
	furnish(LOCKER, 10.35, -5.9, -PI * 0.5)
	furnish(RATIONS, 6.6, -6.2)
	fence(Vector2(-13.0, -9.4), Vector2(13.0, -9.4))
	_jersey(-10.8, -3.0, PI * 0.5)
	_jersey(-10.8, 0.6, PI * 0.5)
	for x: float in [-6.6, 2.6]: _jersey(x, 5.4)
	_cones(-1.8, 3.4, 5)
	if rng.randf() < 0.6: car(pose(8.2, 0, 1.2, 1.4 + rng.randf_range(-0.25, 0.25)))
	else: sandbags(Vector2(6.4, 1.6), Vector2(10.6, 1.6), 4)
	_light_mast(2.4, -8.4)
	_stop_sign(-9.6, 1.6)
	_razor_coil(Vector2(-12.6, 2.2), Vector2(-12.6, -3.8))
	for x: float in [-6.6, -1.8]:
		part(pose(x, HIGH - 0.1, -4.2), Vector3.ZERO, Vector3(0.24, 0.1, 1.5), &"steel", false)
	for i in 4: part(pose(-8.2 + i * 2.1 + rng.randf_range(0.0, 0.9), HIGH + 0.12, rng.randf_range(-7.0, -1.4)), Vector3.ZERO, Vector3(1.1, 0.03, 2.0), &"rust_sheet", false)
	stain(-6.8, -3.6, 1.0)
	stain(-1.6, -5.0, 0.8)
	litter(-4.0, -2.0, 4.4, 14)
	litter(7.4, -5.2, 2.0, 7, 0.02)
	weed_line(Vector2(-13.0, -9.1), Vector2(13.0, -9.1))
	weed_line(Vector2(4.2, -3.5), Vector2(10.8, -3.5), 1.0)
	weeds(-11.0, -5.6, 2.4, 20)
	weeds(9.0, 1.2, 2.6, 14)
	spot(-4.2, 1.02, -5.7)
	spot(-4.2, 1.02, -2.8)
	spot(8.4, 0.86, -6.2)
	spot(5.0, 0.02, -5.9)
	spot(-2.6, 0.0, 1.4)
	spot(12.2, 0.0, -5.0)
	enemies([Vector2(-12, 3), Vector2(2.4, -4), Vector2(11.6, 4)])
