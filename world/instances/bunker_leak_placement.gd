extends RefCounted
## Seeded ceiling leaks. Flooded rooms and live pools always have one overhead; some dry rooms do.
## Runs after the overhead services, so water drips from the lowest thing above the spot.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const SETTINGS: BunkerFacilitySettings = BunkerFacility.DEFAULT_SETTINGS
const ATTEMPTS := 40
const WALL_GAP := 0.6
## Leaks in one room stay this far apart.
const SPACING := 1.4
## Anything lower than this blocks a falling drop. Higher parts are where it comes from.
const REACH_UP := 1.9
const LIME := Color("9a917a")


static func furnish(inside: Node3D) -> void:
	for index in range(1, inside.rooms.size()):
		var room: PoiRoom = inside.rooms[index]
		if InteriorLayout.definition(inside.layout, index).role != &"ordinary": continue
		var rng := RandomNumberGenerator.new()
		rng.seed = ("bunker-leaks:%d:%s" % [inside.layout.seed, room.name]).sha256_text().substr(0, 15).hex_to_int()
		var flood: BunkerFlood = inside.flood_in(index)
		if flood != null:
			var count := clampi(roundi(room.footprint.x * room.footprint.y / SETTINGS.flood_area_per_leak), 1, 4)
			for i in count:
				var over_water := _add(inside, room, rng, SETTINGS.flood_leak_clearance)
				if over_water == null: continue
				over_water.drop -= BunkerFlood.SETTINGS.flood_depth
				over_water.gain_db = SETTINGS.flood_leak_db
				over_water.landed.connect(flood.drip)
			continue
		var pool := _pool_in(room)
		if pool != null:
			var over_pool := _add(inside, room, rng, 0.0, pool)
			if over_pool != null: over_pool.landed.connect(pool.get_node("Pool").drip)
			continue
		if _has_pipe(room) or rng.randf() >= SETTINGS.dry_leak_chance: continue
		var reach := rng.randf_range(0.18, 0.36)
		var leak := _add(inside, room, rng, reach * 1.2)
		if leak == null: continue
		var puddle := BunkerPuddle.new()
		puddle.name = "Puddle"
		puddle.reach = Vector2(reach, reach * rng.randf_range(0.7, 1.0))
		puddle.variation = rng.randf() * 50.0
		puddle.position.y = 0.012 - leak.drop
		leak.add_child(puddle)
		leak.landed.connect(puddle.drip)


static func _add(inside: Node3D, room: PoiRoom, rng: RandomNumberGenerator, clearance: float, pool: BunkerHazard = null) -> BunkerDrip:
	var blocked: Array[AABB] = []
	# Sideways only, or the floor slab would block every column.
	var around := Vector3(clearance, 0, clearance)
	if pool == null:
		for box in Rules.room_geometry(room).obstacles:
			if box.position.y < REACH_UP: blocked.append(AABB(box.position - around, box.size + around * 2.0))
	var half := room.footprint * 0.5 - Vector2.ONE * WALL_GAP
	for attempt in ATTEMPTS:
		var floor_point := Vector3(rng.randf_range(-half.x, half.x), 0, rng.randf_range(-half.y, half.y))
		if pool != null:
			# The middle of the pool, clear of the box and cable against the wall.
			var spread := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.5)
			floor_point = pool.transform * Vector3(spread.x * 0.9, 0, 0.9 + spread.y * 0.6)
		var column := AABB(floor_point + Vector3(-0.02, 0.05, -0.02), Vector3(0.04, REACH_UP, 0.04))
		if blocked.any(func(box: AABB) -> bool: return box.intersects(column)): continue
		if inside.leaks.any(func(other: BunkerDrip) -> bool:
			return other.get_parent() == room and Vector2(other.position.x - floor_point.x, other.position.z - floor_point.z).length() < SPACING): continue
		var source := _overhead(room, floor_point)
		if source.is_empty(): continue
		var leak := BunkerDrip.new()
		leak.name = "Leak"
		leak.position = source.position
		leak.drop = source.position.y
		leak.period = rng.randf_range(SETTINGS.leak_period.x, SETTINGS.leak_period.y)
		if source.concrete: _stain(leak, rng)
		room.add_child(leak, true)
		inside.leaks.append(leak)
		return leak
	return null


## The underside of the lowest ceiling part above a floor point. Empty when a lamp or loose cable is in the way.
static func _overhead(room: PoiRoom, floor_point: Vector3) -> Dictionary:
	var best := {}
	var from := floor_point + Vector3.UP * REACH_UP
	for part in room.get_node("Visuals").get_children():
		var visual := part as MeshInstance3D
		if visual == null or visual.mesh == null or visual.is_queued_for_deletion(): continue
		var box := visual.transform * visual.get_aabb()
		if box.end.y < REACH_UP or not AABB(from - Vector3(0.05, 0, 0.05), Vector3(0.1, 4, 0.1)).intersects(box): continue
		var into := visual.transform.affine_inverse()
		var hit := visual.mesh.generate_triangle_mesh().intersect_ray(into * from, into.basis * Vector3.UP)
		if hit.is_empty(): continue
		var at: Vector3 = visual.transform * hit.position
		if not best.is_empty() and at.y >= best.position.y: continue
		best = {"position": at, "name": str(visual.name)}
	if best.is_empty() or best.position.y > room.clear_height + 0.05: return {}
	if not ["Ceiling", "Beam", "Overhead"].any(func(prefix: String) -> bool: return best.name.begins_with(prefix)): return {}
	if best.name.begins_with("OverheadCable"): return {}
	best.concrete = not best.name.begins_with("OverheadRuns")
	return best


## Damp concrete with a lime tip that the drop hangs from. Metal runs just drip.
static func _stain(leak: BunkerDrip, rng: RandomNumberGenerator) -> void:
	var stain := BunkerPuddle.new()
	stain.name = "Stain"
	stain.ceiling_stain = true
	stain.reach = Vector2(rng.randf_range(0.16, 0.4), rng.randf_range(0.16, 0.4))
	stain.variation = rng.randf() * 50.0
	stain.transform = Transform3D(Basis(Vector3.RIGHT, PI), Vector3.DOWN * 0.006)
	leak.add_child(stain)
	var length := rng.randf_range(0.02, 0.07)
	var parts := PropMesh.new()
	parts.limb(Vector3.ZERO, Vector3.DOWN * length, rng.randf_range(0.012, 0.022), 0.003, LIME, 7)
	var tip := MeshInstance3D.new()
	tip.name = "Lime"
	tip.mesh = parts.st.commit()
	tip.material_override = PropMesh.material()
	leak.add_child(tip)


static func _pool_in(room: PoiRoom) -> BunkerHazard:
	for child in room.get_children():
		if child is BunkerHazard and child.kind == BunkerHazard.Kind.WATER: return child
	return null


static func _has_pipe(room: PoiRoom) -> bool:
	return room.get_node("Furnishings").get_children().any(func(fixture: Node) -> bool:
		return fixture is BunkerFacilityProp and fixture.kind == BunkerFacilityProp.Kind.PIPE)
