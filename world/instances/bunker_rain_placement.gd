extends RefCounted
## Seeded choice of the one flooded room whose ceiling lets water through like rain.
## Runs after the navigation bake: it moves nothing, and rays find what the drops land on.

const Leaks := preload("res://world/instances/bunker_leak_placement.gd")
const Alarms := preload("res://world/instances/bunker_alarm_placement.gd")
const SETTINGS: BunkerFacilitySettings = BunkerFacility.DEFAULT_SETTINGS
const WALL_GAP := 0.12
## The highest thing a drop splashes on, such as a tall cabinet.
const REACH_UP := 1.9
## Floor area that one damp patch of ceiling stands for.
const AREA_PER_STAIN := 7.0
## The largest halls spread this many streams more thinly.
const MOST_STREAMS := 1600.0


## share overrides the chance that a bunker has a rain room.
static func furnish(inside: Node3D, share := SETTINGS.rain_chance) -> void:
	# A pit would drown somebody who cannot see it through the falling water. A corridor is
	# no detour, and may hold an alarm sensor.
	var shallow: Array = inside.floods.filter(func(flood: BunkerFlood) -> bool:
		return not flood.pit.has_area() and not Alarms.is_corridor(inside, flood.room_index))
	var rng := RandomNumberGenerator.new()
	rng.seed = ("bunker-rain:%d" % inside.layout.seed).sha256_text().substr(0, 15).hex_to_int()
	if rng.randf() >= share or shallow.is_empty(): return
	var flood: BunkerFlood = shallow[rng.randi_range(0, shallow.size() - 1)]
	var streams := _streams(flood, rng)
	if streams.is_empty(): return
	var rain := BunkerDownpour.new()
	rain.name = "Downpour"
	_soak_ceiling(rain, flood.room, rng)
	flood.add_child(rain)
	rain.setup(flood, streams, rng.randi())
	inside.noise.downpour = rain


## Room-local landing points, with the height of the fall in w. Lamps and loose cables
## keep what is under them dry.
static func _streams(flood: BunkerFlood, rng: RandomNumberGenerator) -> PackedVector4Array:
	var streams := PackedVector4Array()
	var half := flood.room.footprint * 0.5 - Vector2.ONE * WALL_GAP
	var space := flood.get_world_3d().direct_space_state
	var step := maxf(1.0 / sqrt(SETTINGS.rain_density), sqrt(half.x * half.y * 4.0 / MOST_STREAMS))
	var x := -half.x
	while x < half.x:
		var z := -half.y
		while z < half.y:
			var spot := Vector3(minf(x + rng.randf() * step, half.x), 0, minf(z + rng.randf() * step, half.y))
			z += step
			var source := Leaks.overhead(flood.room, spot)
			if source.is_empty(): continue
			var from := flood.to_global(spot + Vector3.UP * REACH_UP)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, flood.to_global(spot + Vector3.DOWN * 0.1), 1))
			var landing: float = BunkerFlood.SETTINGS.flood_depth
			if not hit.is_empty(): landing = maxf(landing, flood.to_local(hit.position).y)
			streams.append(Vector4(spot.x, landing, spot.z, source.position.y - landing))
		x += step
	return streams


static func _soak_ceiling(rain: BunkerDownpour, room: PoiRoom, rng: RandomNumberGenerator) -> void:
	for i in ceili(room.footprint.x * room.footprint.y / AREA_PER_STAIN):
		var reach := rng.randf_range(0.5, 1.1)
		var half := room.footprint * 0.5 - Vector2.ONE * (reach + 0.2)
		var source := Leaks.overhead(room, Vector3(rng.randf_range(-half.x, half.x), 0, rng.randf_range(-half.y, half.y)))
		var turn := rng.randf() * TAU
		var variation := rng.randf() * 50.0
		if source.is_empty() or not source.name.begins_with("Ceiling"): continue
		var stain := BunkerPuddle.new()
		stain.name = "Stain"
		stain.ceiling_stain = true
		stain.reach = Vector2(reach, reach * rng.randf_range(0.6, 1.0))
		stain.variation = variation
		stain.transform = Transform3D(Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, PI), source.position + Vector3.DOWN * 0.006)
		rain.add_child(stain, true)
