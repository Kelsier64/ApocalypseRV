extends "res://world/roadside_pois/seeded/seeded_site.gd"
## Roadside repair shop, open equipment barn, or a shop whose roof came down.
const WORKBENCH := preload("res://world/poi_kit/furniture/bunker/vice_workbench.tscn")
const WALL_SHELF := preload("res://world/poi_kit/furniture/bunker/wall_shelf.tscn")
const LOCKER := preload("res://world/poi_kit/furniture/bunker/locker_graybox.tscn")
const DESK := preload("res://world/poi_kit/furniture/bunker/desk_station.tscn")
const TABLE := preload("res://world/poi_kit/furniture/bunker/utility_table.tscn")
const BEDROLL := preload("res://world/poi_kit/furniture/bunker/bedroll.tscn")
const TRACTOR := preload("res://assets/models/field_tractor/field_tractor.tscn")
const COMPRESSOR := preload("res://assets/models/depot_air_compressor/depot_air_compressor.glb")
## Wide enough for the monsters that share the walking navigation.
const ENTRY := Vector2(1.6, 2.4)
const WALLS: Array[StringName] = [&"block", &"corrugated", &"plaster"]


func _compose() -> void:
	match layout:
		0: _repair_shop()
		1: _equipment_barn()
		2: _fallen_shop()


func _compressor(x: float, z: float, yaw: float) -> void:
	solid(Vector3(1.4, 0.95, 0.62), pose(x, 0.475, z, yaw))
	if not show_meshes: return
	var model: Node3D = COMPRESSOR.instantiate()
	model.transform = pose(x, 0, z, yaw)
	$Visuals.add_child(model, true)


func _repair_shop() -> void:
	const HIGH := 3.7
	var area := rect(-8, -8.5, 11, 7.5)
	var finish: StringName = WALLS[rng.randi_range(0, 2)]
	kit.slab(area, 0.02, &"slab", {"thickness": 0.12})
	room(area, HIGH, finish, {
		&"front": [BuildingKit.door(3.0, Vector2(3.4, 3.0)), BuildingKit.door(6.5, ENTRY), BuildingKit.window(9.4, Vector2(1.6, 1.1), 1.0, &"broken")],
		&"back": [BuildingKit.door(1.7, ENTRY), BuildingKit.window(5.6, Vector2(1.4, 0.7), 2.2, &"broken"), BuildingKit.window(8.8, Vector2(1.4, 0.7), 2.2)],
		&"right": [BuildingKit.window(3.0, Vector2(1.2, 1.0), 1.1, &"none")],
	}, {"plinth": &"concrete"} if finish != &"corrugated" else {})
	kit.roof(area, HIGH + 0.18, &"corrugated", {"thickness": 0.18, "overhang": 0.45})
	# The roller shutter jammed on its way up.
	var jam := rng.randf_range(0.0, 0.06)
	kit.box(at(-5, 2.62, -1.0), Vector3(3.36, 0.85, 0.06), &"corrugated", {"basis": Basis(Vector3.BACK, jam * mirror), "hung": true, "embedded": true, "solid": true})
	kit.box(at(-5, 3.3, -1.32), Vector3(3.7, 0.42, 0.42), &"trim", {"hung": true})
	wall(Vector2(0, -8.4), Vector2(0, -1.1), HIGH, &"plaster", {"thickness": 0.12, "openings": [BuildingKit.door(4.3, ENTRY)]})
	# Bay: a car left half inside, a tractor on its last job, or stacked stock.
	furnish(WORKBENCH, -5.9, -7.95)
	furnish(WALL_SHELF, -7.58, -5.6, PI * 0.5)
	_compressor(-2.6, -7.9, 0.0)
	match rng.randi_range(0, 2):
		0: car(pose(-5, 0.02, -1.6, rng.randf_range(-0.05, 0.05)))
		1: furnish(TRACTOR, -4.6, -4.4, rng.randf_range(-0.4, 0.4) + PI * float(rng.randi_range(0, 1)))
		2:
			furnish(CRATE_STACK, -7.4, -2.6, PI * 0.5)
			crates(-3.6, -3.4, 2, 0.9)
	furnish(DESK, 2.1, -3.4, -PI * 0.5)
	furnish(LOCKER, 2.55, -5.9, -PI * 0.5)
	if rng.randf() < 0.5: furnish(BEDROLL, 0.65, -7.0, PI * 0.5)
	# Lean-to and yard on the open side.
	for z: float in [-8.1, -4.4]: kit.column(Vector2(6.3 * mirror, z), 0.0, 2.55, &"steel", {"size": 0.12})
	part(pose(4.85, 2.72, -6.25, 0, Vector3(0, 0, -0.1)), Vector3.ZERO, Vector3(3.5, 0.07, 4.6), &"corrugated")
	furnish(CRATE_STACK, 3.75, -7.4, PI * 0.5)
	tyres(5.6, -5.4, rng.randi_range(3, 5))
	scrap_heap(9.6, -4.2, rng.randf_range(1.7, 2.3))
	drum(8.2, 0.6)
	drum(8.95, 0.9, rng.randf() < 0.5)
	pallets(-9.6, -2.2, rng.randi_range(2, 6))
	# Years of weather: patched roof, blank fascia board, boarded glass, dead lights.
	for i in rng.randi_range(3, 5):
		part(pose(-7.0 + i * 2.1 + rng.randf_range(0.0, 0.45), HIGH + 0.195, rng.randf_range(-7.6, -2.0)), Vector3.ZERO, Vector3(rng.randf_range(0.9, 1.6), 0.03, rng.randf_range(1.6, 2.6)), &"rust_sheet", false)
	shape.limb(at(1.6, HIGH + 0.1, -7.2), at(1.6, HIGH + 1.0, -7.2), 0.16, 0.16, STEEL, 9, DARK)
	shape.prism(0.3, 0.05, 0.16, pose(1.6, HIGH + 1.05, -7.2), RUST, 9)
	part(pose(-0.9, 3.12, -0.84, 0, Vector3(0, 0, rng.randf_range(-0.05, 0.02))), Vector3.ZERO, Vector3(3.6, 0.62, 0.07), &"accent", false)
	for side: float in [-6.76, -3.24]: part(pose(side, 1.5, -0.84), Vector3.ZERO, Vector3(0.09, 3.0, 0.1), &"trim", false)
	for x: float in [-8.0, 3.0]:
		part(pose(x, 1.85, -0.8), Vector3.ZERO, Vector3(0.1, 3.7, 0.1), &"steel", false)
	if rng.randf() < 0.55:
		for i in 3: part(pose(1.4, 1.25 + i * 0.36, -0.85 + i * 0.045, 0, Vector3(0, 0, rng.randf_range(-0.12, 0.12))), Vector3.ZERO, Vector3(2.05, 0.19, 0.04), &"wood")
	for x: float in [-5.8, -2.4, 1.5]:
		part(pose(x, HIGH - 0.14, -4.8), Vector3.ZERO, Vector3(0.24, 0.1, 1.4), &"steel", false)
	shape.wire(at(-2.4, HIGH - 0.1, -4.1), at(-2.2, 2.35, -3.7), 0.05, 0.02, DARK, 4)
	stain(-5.0, -4.6, 1.0, 0.02)
	stain(5.0, -6.2, 0.7)
	litter(-4.6, -5.0, 2.6, 7, 0.02)
	litter(1.5, -4.6, 1.2, 6, 0.02)
	litter(3.4, 1.2, 3.0, 6)
	weed_line(Vector2(-8.2, -8.8), Vector2(-8.2, -0.9))
	weed_line(Vector2(-8.0, -8.8), Vector2(3.0, -8.8))
	weed_line(Vector2(-3.0, -0.7), Vector2(3.2, -0.7), 1.0)
	weeds(9.4, -4.2, 3.2, 26)
	weeds(-9.6, -2.4, 1.6, 10)
	spot(-6.4, 0.95, -7.9, Vector3(-3.9, 0.02, -6.4))
	spot(2.5, 0.86, -3.4, Vector3(1.0, 0.02, -2.0))
	spot(4.9, 0.0, -6.4, Vector3(4.9, 0, -6.4))
	spot(-10.4, 0.0, -5.6, Vector3(-10.4, 0, -5.6))
	spot(-1.2, 0.02, -6.0)
	spot(7.0, 0.0, -1.6)
	enemies([Vector2(7.4, -8.6), Vector2(-10.6, 1.5), Vector2(10.8, 1.5)])
	$BarrelDecoy.position = at(7.0, 0, 2.6)


func _equipment_barn() -> void:
	const BAY := 3.8
	const BACK := -9.0
	const FRONT := -2.6
	var left := -11.4
	var right := left + BAY * 4.0
	kit.slab(rect(left, BACK, BAY * 4.0, FRONT - BACK), 0.02, &"slab", {"thickness": 0.12})
	wall(Vector2(right, BACK), Vector2(left, BACK), 2.95, &"corrugated", {"corner": &"cover"})
	wall(Vector2(left, BACK), Vector2(left, FRONT), 2.95, &"corrugated", {"corner": &"butt"})
	var pitch := atan2(0.95, FRONT - BACK)
	var lost := rng.randi_range(0, 3)
	for i in 5:
		var x := left + BAY * i
		kit.column(Vector2(x * mirror, FRONT), 0.0, 3.85, &"wood", {"size": 0.2})
		kit.beam(at(x, 3.02, BACK), at(x, 3.96, FRONT + 0.3), Vector2(0.12, 0.18), &"wood")
		if i == 4: break
		if i == lost:
			# The lost sheets hang from the back wall into the bay.
			part(pose(x + BAY * 0.5, 1.75, BACK + 1.15, 0, Vector3(0.75, 0, 0.05)), Vector3.ZERO, Vector3(BAY - 0.5, 0.05, 3.0), &"corrugated")
			continue
		var sheet := pose(x + BAY * 0.5, 3.62, (BACK + FRONT) * 0.5 + 0.15, 0, Vector3(-pitch, 0, 0))
		part(sheet, Vector3.ZERO, Vector3(BAY, 0.06, 7.3), &"rust_sheet" if rng.randf() < 0.35 else &"corrugated")
		for z: float in [-2.6, 0.0, 2.6]: part(sheet, Vector3(0, -0.1, z), Vector3(BAY - 0.1, 0.14, 0.08), &"wood", false)
		if rng.randf() < 0.6: part(sheet, Vector3(rng.randf_range(-1.0, 1.0), 0.04, rng.randf_range(-2.0, 2.0)), Vector3(1.0, 0.03, 2.2), &"rust_sheet", false)
	kit.beam(at(left, 3.75, FRONT), at(right, 3.75, FRONT), Vector2(0.14, 0.24), &"wood", {"solid": true})
	var uses := [0, 1, 2]
	for i in range(2, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: int = uses[i]
		uses[i] = uses[j]
		uses[j] = swap
	var slot := 0
	for i in 4:
		var x := left + BAY * (i + 0.5)
		if i == lost:
			spot(x, 0.02, -4.2, Vector3(x, 0.02, -4.2))
			continue
		match uses[slot]:
			0:
				furnish(TRACTOR, x, -5.6, rng.randf_range(-0.12, 0.12))
				spot(x + 1.35, 0.02, -3.6)
			1:
				furnish(WORKBENCH, x - 0.7, -8.45)
				furnish(WALL_SHELF, x + 1.0, -8.55)
				spot(x - 0.9, 0.95, -8.4, Vector3(x, 0.02, -6.2))
			2:
				furnish(CRATE_STACK, x - 0.9, -8.4)
				pallets(x + 0.9, -8.2, rng.randi_range(2, 5))
				_compressor(x + 0.7, -5.4, 0.3)
				spot(x - 0.6, 0.02, -6.4, Vector3(x - 0.6, 0.02, -6.4))
		slot += 1
	# A chain hoist still hangs from the front beam.
	var hoist := left + BAY * (0.5 + rng.randi_range(0, 3))
	shape.block(Vector3(0.2, 0.3, 0.2), at(hoist, 3.3, FRONT), Color("8a7440"))
	shape.wire(at(hoist, 3.3, FRONT), at(hoist, 2.25, FRONT), 0.0, 0.035, DARK, 2)
	shape.block(Vector3(0.1, 0.16, 0.05), at(hoist, 2.1, FRONT), RUST)
	for i in 2: shape.box(Vector3(BAY - 1.0, 0.03, 1.0), pose(left + BAY * (lost + 0.5) + i * 0.4, 0.05 + i * 0.05, 0.4 + i * 0.5, rng.randf_range(-0.5, 0.5), Vector3(0.03, 0, 0.02)), RUST if i else STEEL)
	stain(left + BAY * 1.5, -5.2, 0.9, 0.02)
	litter(-4.0, -5.6, 5.0, 14, 0.02)
	weed_line(Vector2(left, BACK - 0.3), Vector2(right, BACK - 0.3))
	weed_line(Vector2(left - 0.3, BACK), Vector2(left - 0.3, FRONT))
	weed_line(Vector2(left, FRONT + 0.3), Vector2(right, FRONT + 0.3), 0.8)
	weeds(8.6, -5.2, 3.6, 34)
	# Raised fuel tank with its drip drum.
	var tank := Vector2(8.2, -6.6)
	for x: float in [-0.9, 0.9]:
		for z: float in [-0.6, 0.6]: kit.column(Vector2((tank.x + x) * mirror, tank.y + z), 0.0, 1.75, &"steel", {"size": 0.12})
	shape.limb(at(tank.x - 1.5, 2.45, tank.y), at(tank.x + 1.5, 2.45, tank.y), 0.75, 0.75, Color("6f7672"), 12, STEEL)
	solid(Vector3(3.0, 1.4, 1.35), pose(tank.x, 2.45, tank.y))
	for side: float in [-0.68, 0.68]:
		shape.beam(at(tank.x - 0.9, 0.25, tank.y + side), at(tank.x + 0.9, 1.55, tank.y + side), 0.05, 0.05, RUST)
	for hoop: float in [-0.95, 0.95]:
		shape.limb(at(tank.x + hoop - 0.05, 2.45, tank.y), at(tank.x + hoop + 0.05, 2.45, tank.y), 0.775, 0.775, RUST_DARK, 12)
	shape.wire(at(tank.x + 1.3, 1.8, tank.y + 0.4), at(tank.x + 1.9, 0.06, tank.y + 0.9), 0.12, 0.05, DARK, 6)
	stain(tank.x + 1.2, tank.y + 0.4, 0.8)
	drum(tank.x + 2.2, tank.y + 0.3)
	scrap_heap(9.8, -1.6, rng.randf_range(1.5, 2.1))
	tyres(5.4, -8.3, rng.randi_range(2, 5))
	tyres(6.3, -8.7, rng.randi_range(1, 3))
	if rng.randf() < 0.6: car(pose(-8.8, 0, 3.2, 1.2 + rng.randf_range(-0.3, 0.3)))
	else: pallets(-8.6, 1.6, rng.randi_range(3, 7))
	spot(6.0, 0.0, -4.6, Vector3(6.0, 0, -4.6))
	spot(8.2, 0.0, -6.6)
	enemies([Vector2(6.8, 1.0), Vector2(-5.2, 1.6), Vector2(11.8, -8.8)])
	$BarrelDecoy.position = at(5.2, 0, -1.0)


func _fallen_shop() -> void:
	const HIGH := 3.2
	var finish: StringName = &"block" if rng.randf() < 0.6 else &"plaster"
	kit.slab(rect(-6.5, -8.5, 10.5, 7), 0.02, &"slab", {"thickness": 0.12})
	var plinth := {"plinth": &"concrete"}
	# The west half stands.
	wall(Vector2(-6.5, -1.5), Vector2(-1, -1.5), HIGH, finish, {"corner": &"cover", "plinth": &"concrete",
		"openings": [BuildingKit.window(1.5, Vector2(1.3, 1.1), 1.0, &"broken"), BuildingKit.door(3.9, ENTRY)]})
	wall(Vector2(-1, -8.5), Vector2(-6.5, -8.5), HIGH, finish, {"corner": &"cover", "plinth": &"concrete", "openings": [BuildingKit.window(3.4, Vector2(1.4, 0.7), 1.9, &"none")]})
	wall(Vector2(-6.5, -8.5), Vector2(-6.5, -1.5), HIGH, finish, {"corner": &"butt", "plinth": &"concrete"})
	wall(Vector2(-1, -8.5), Vector2(-1, -1.5), HIGH, finish, {"corner": &"butt", "openings": [BuildingKit.door(4.5, Vector2(1.8, 2.4))]})
	kit.slab(rect(-6.9, -8.9, 6.0, 7.8), HIGH + 0.2, &"slab")
	# The east half came down: its roof leans from the party wall to the rubble.
	var fall := rng.randf_range(0.36, 0.42)
	var tilt := pose(-0.95 + 2.75 * cos(fall), 3.05 - 2.75 * sin(fall), -5.0, 0, Vector3(0, 0, -fall))
	kit.box(at(3.85, 0.38, -5.0), Vector3(0.2, 0.76, 6.8), finish, {"solid": true, "embedded": true})
	part(tilt, Vector3.ZERO, Vector3(5.5, 0.2, 6.3), &"slab")
	for run: Array in [[-0.9, 0.5, 2.0], [0.5, 1.9, 1.3], [1.9, 4.0, 0.7]]:
		for z: float in [-1.5, -8.5]:
			var tall: float = run[2] * rng.randf_range(0.8, 1.1)
			if z == -1.5 and run[0] == 0.5: continue
			kit.box(at((run[0] + run[1]) * 0.5, tall * 0.5, z), Vector3(run[1] - run[0], tall, 0.2), finish, {"solid": true, "embedded": true})
	# Joists went down with the slab; bars stick out where it tore.
	for z: float in [-2.4, -0.8, 0.8, 2.4]: part(tilt, Vector3(0, -0.17, z), Vector3(5.2, 0.14, 0.12), &"steel", false)
	for i in 9:
		var bar := tilt * Vector3(mirror * 2.7, rng.randf_range(-0.05, 0.05), -2.9 + i * 0.72)
		shape.limb(bar, bar + at(rng.randf_range(0.25, 0.6), rng.randf_range(-0.25, 0.2), rng.randf_range(-0.2, 0.2)), 0.012, 0.012, RUST, 5)
	shape.rubble(at(4.4, 0, -5.0), 2.0, 26, Color("84857f"), rng, 0.8)
	solid(Vector3(1.6, 0.5, 4.6), pose(4.4, 0.25, -5.0))
	shape.rubble(at(1.2, 0, -0.4), 1.2, 10, Color("84857f"), rng, 0.5)
	for i in 4:
		var x := rng.randf_range(2.5, 6.0)
		var z := rng.randf_range(-8.0, -2.0)
		shape.beam(at(x, 0.1, z), at(x + rng.randf_range(0.8, 1.8), rng.randf_range(0.5, 1.5), z + rng.randf_range(-0.8, 0.8)), 0.05, 0.05, RUST_DARK)
	for x: float in [-6.95, -0.95]: part(pose(x, HIGH + 0.32, -5.0), Vector3.ZERO, Vector3(0.14, 0.24, 7.8), finish, false)
	for z: float in [-8.85, -1.15]: part(pose(-3.95, HIGH + 0.32, z), Vector3.ZERO, Vector3(5.86, 0.24, 0.14), finish, false)
	part(pose(-3.9, 2.82, -1.36, 0, Vector3(0, 0, rng.randf_range(0.03, 0.12))), Vector3.ZERO, Vector3(3.0, 0.5, 0.06), &"accent", false)
	part(pose(-3.6, HIGH - 0.1, -5.0, 0.1), Vector3.ZERO, Vector3(0.24, 0.1, 1.4), &"steel", false)
	litter(-3.6, -5.0, 2.6, 12, 0.02)
	litter(0.0, -5.0, 1.4, 5, 0.02)
	litter(-1.0, 1.4, 3.2, 6)
	weed_line(Vector2(-6.8, -8.8), Vector2(-6.8, -1.2))
	weed_line(Vector2(-6.4, -8.8), Vector2(4.0, -8.8))
	weed_line(Vector2(-6.4, -1.2), Vector2(-3.6, -1.2))
	weeds(4.8, -4.8, 3.0, 34)
	weeds(-10.4, -7.0, 2.4, 20)
	furnish(WORKBENCH, -4.9, -7.95)
	furnish(WALL_SHELF, -6.08, -5.2, PI * 0.5)
	if rng.randf() < 0.5: furnish(TABLE, -2.2, -7.95)
	else: furnish(BEDROLL, -2.2, -7.9)
	furnish(LOCKER, -5.95, -2.3, PI * 0.5)
	car(pose(8.6, 0, -4.4, rng.randf_range(-0.5, 0.5)))
	tyres(6.6, 0.2, rng.randi_range(2, 4))
	pallets(-8.6, -4.2, rng.randi_range(2, 6))
	drum(-8.5, -1.9, rng.randf() < 0.5)
	scrap_heap(-10.8, -7.6, rng.randf_range(1.3, 1.8))
	spot(-5.3, 0.95, -7.9, Vector3(-3.6, 0.02, -5.6))
	spot(0.1, 0.02, -5.2, Vector3(0.1, 0.02, -5.2))
	spot(-8.9, 0.0, 0.8, Vector3(-8.9, 0, 0.8))
	spot(6.4, 0.0, -7.6, Vector3(6.4, 0, -7.6))
	spot(-3.2, 0.02, -3.2)
	spot(0.0, 0.02, -6.7)
	enemies([Vector2(11.6, -8.0), Vector2(-10.6, -1.2), Vector2(9.6, 1.6)])
	$BarrelDecoy.position = at(4.6, 0, 1.4)
