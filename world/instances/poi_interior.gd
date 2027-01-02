extends Node3D
class_name PoiInterior
## Geometry comes from the saved manifest; actors belong to this World3D.

## The jackpot has come up off the floor for the first time.
signal cargo_lifted(position: Vector3)
signal floor_powered(position: Vector3)

const PROFILE: InteriorProfile = preload("res://world/instances/catalog/bunker.tres")
const WALL = preload("res://world/poi_kit/materials/bunker/concrete.tres")
const CARGO_SCRAPE: SoundEvent = preload("res://assets/audio/events/bunker/cargo_scrape.tres")
const DARK_ADAPTATION_PROFILE: DarkAdaptationProfile = preload("res://world/instances/interior_dark_adaptation.tres")
const BUNKER_STAIR_ACCESS = preload("res://world/instances/bunker_stair_access.gd")
const BUNKER_FACILITY_PLACEMENT = preload("res://world/instances/bunker_facility_placement.gd")
const BUNKER_FINISH = preload("res://world/instances/bunker_room_finish.gd")
const BUNKER_STAIRS = preload("res://world/instances/bunker_stair_variation.gd")
const BUNKER_FURNITURE = preload("res://world/instances/bunker_room_furniture.gd")
const MEGASHELTER_FURNITURE = preload("res://world/instances/megashelter_room_furniture.gd")
const ContentPlacement = preload("res://world/instances/interior_content_placement.gd")
var profile_id: StringName = &"bunker"
var profile: InteriorProfile = PROFILE
var exterior_area := 1000.0
var layout: Dictionary
var rooms: Array[PoiRoom] = []
var entities: Node3D
var exit_door: PoiEntrance
var link_doors: Dictionary = {}
var link_return_transforms: Dictionary = {}
var navigation: NavigationRegion3D
var hazards: Array[BunkerHazard] = []
var floods: Array[BunkerFlood] = []
## Drips from the ceiling. Leaking wall pipes keep their own.
var leaks: Array[BunkerDrip] = []
var facility: BunkerFacility
var network: DispatchNetwork ## Set before build; null outside a world.
var station: RelayStation
var noise: IndoorNoise
var generators: Array[BunkerGenerator] = [] # Indexed by floor, starting at the entrance.
var alarms: Array[BunkerAlarm] = [] # Only floors with sensors.
var cancelled := false
var build_timeout_ms := 60000
var room_count := 0
var target_floors := 0
var instance_id := ""
var populate_content := true
## Where the Overprint of this bunker sleeps at first. Null without one.
var overprint_bed: Variant
var content := BunkerContent.empty()
var explored: Array[String] = []
var build_msec := 0
var navigation_msec := 0
var rebaking := false
var current_room := 0
var current_floor := 0
var _sample_time := 0.0
var _visitors: Array = [] # Players let in and still down here.
var _map: Control

func build(seed_value: int, saved: Dictionary = {}) -> bool:
	var started := Time.get_ticks_msec()
	profile = InteriorProfiles.get_profile(profile_id)
	if profile == null or not profile.validate().is_empty(): return false
	if not saved.is_empty() and not CheckpointSchema.poi_error({"interior": saved}).is_empty(): return false
	if saved.has("layout"):
		if saved.layout.profile != str(profile_id): return false
		layout = saved.layout.duplicate(true)
	elif profile_id == &"megashelter":
		layout = MegashelterInteriorLayout.generate(seed_value, exterior_area, profile, is_opening_floor())
	else:
		layout = InteriorLayout.generate(seed_value, room_count, profile, target_floors)
	if layout.is_empty() or not InteriorLayout.validate(layout, profile).is_empty(): return false
	if saved.has("explored"): explored.assign(saved.explored)
	set_meta("entity_domain", true)
	entities = Node3D.new()
	entities.name = "WorldEntities"
	add_child(entities)
	noise = IndoorNoise.new()
	noise.name = "IndoorNoise"
	noise.rules = BunkerContent.BEHAVIOR
	add_child(noise)
	var environment := WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	environment.environment = BunkerLighting.create_environment()
	add_child(environment)
	if profile_id == &"bunker":
		var air := preload("res://world/instances/bunker_air.gd").new()
		air.name = "Air"
		air.environment = environment.environment
		add_child(air)
	var adaptation := NightVisionEffect.new()
	adaptation.name = "DarkAdaptation"
	adaptation.profile = DARK_ADAPTATION_PROFILE
	add_child(adaptation)
	navigation = NavigationRegion3D.new()
	# Static Item supports save paths relative to this root.
	navigation.name = "MegashelterGeometry" if profile_id == &"megashelter" else "BunkerGeometry"
	add_child(navigation)
	var dark_rooms: Array[String] = MegashelterInteriorLighting.dark_room_ids(layout, profile) if profile_id == &"megashelter" else BunkerLighting.dark_room_ids(layout, profile)
	if profile_id == &"megashelter" and not _powered():
		dark_rooms.assign(layout.rooms.map(func(data: Dictionary) -> String: return data.id))
	var facility_sources: Array[BunkerFacilityProp] = []
	for i in layout.rooms.size():
		var data: Dictionary = layout.rooms[i]
		var definition := InteriorLayout.definition(layout, i, profile)
		var room := definition.scene.instantiate() as PoiRoom
		room.name = data.id
		room.transform = data.transform
		navigation.add_child(room)
		rooms.append(room)
		if definition.selection_group == &"dispatch":
			MegashelterInteriorLighting.apply(room, definition, false)
			station = RelayStation.new()
			station.name = "RelayStation"
			station.setup(self, DispatchRoom.furnish(room, DispatchRoom.mirrored(int(layout.seed))), network)
			add_child(station)
		elif profile_id == &"megashelter":
			var supply_room := is_opening_floor() and (str(room.room_id).begins_with("storage") or str(room.room_id).begins_with("services"))
			MegashelterInteriorLighting.apply(room, definition, not supply_room and str(data.id) in dark_rooms)
			if supply_room:
				# Reach the wall shelves and the generator aisle even in a wide module.
				for light: OmniLight3D in room.find_children("*", "OmniLight3D", true, false):
					light.omni_range = room.footprint.length() * 0.8
					light.omni_attenuation = 1.15
			else: BunkerLighting.add_faults(room, int(layout.seed), str(data.id))
		else: BunkerLighting.apply(room, definition, str(data.id) in dark_rooms)
		if profile_id == &"bunker":
			BUNKER_STAIRS.apply(room, int(layout.seed), str(data.id))
			BUNKER_FINISH.apply(room, int(layout.seed), str(data.id))
			BunkerLighting.vary(room, int(layout.seed), str(data.id))
			BunkerLighting.add_faults(room, int(layout.seed), str(data.id))
		for socket in room.get_node("DoorSockets").get_children():
			if not InteriorLayout.used(layout, i, str(socket.socket_id)) and not InteriorLayout.collapsed(layout, i, str(socket.socket_id)):
				_seal(room, socket)
		if profile_id == &"megashelter": room.call("finish_sealed_sockets", data.connections)
		if profile_id == &"bunker":
			# Sealed doorways are plain wall by now, so furniture can stand against them.
			BUNKER_FURNITURE.furnish(room, int(layout.seed), str(data.id))
			facility_sources.append_array(BUNKER_FACILITY_PLACEMENT.furnish(room, int(layout.seed), str(data.id)))
		if i % 4 == 3:
			await get_tree().process_frame
			if cancelled or Time.get_ticks_msec() - started > build_timeout_ms: return false
	if station != null: station.wire()
	if profile_id == &"megashelter":
		# The stairs door is hung after the bake. Its first choice keeps clear floor until then.
		var stairs := _stair_candidates()
		facility_sources = MEGASHELTER_FURNITURE.furnish(layout, rooms, stairs[0] if not stairs.is_empty() else {})
	if profile_id == &"bunker":
		for level in mini(2, InteriorLayout.floor_count(layout)):
			var floor_rooms := rooms.filter(func(room: PoiRoom) -> bool: return floor_at(room.global_position) == level)
			var generator := BUNKER_FACILITY_PLACEMENT.place_generator(floor_rooms, int(layout.seed), level)
			if generator == null:
				push_error("No generator placement for bunker %d floor %d" % [layout.seed, level])
				return false
			generators.append(generator)
			generator.started.connect(_start_floor_power.bind(level))
		_place_floods()
		preload("res://world/instances/bunker_hazard_placement.gd").furnish(self)
		for room in rooms:
			preload("res://world/instances/bunker_services.gd").furnish(room)
			preload("res://world/instances/bunker_room_dressing.gd").furnish(room, int(layout.seed))
		preload("res://world/instances/bunker_leak_placement.gd").furnish(self)
	_add_exit()
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.agent_radius = 0.5
	mesh.agent_height = 2.0
	mesh.agent_max_climb = 0.25
	mesh.agent_max_slope = 40.0
	mesh.cell_size = 0.25
	mesh.cell_height = 0.25
	# Stairs stack a landing over their own entrance. Other partitions, or merged
	# regions, drop flights there or join the two levels with a false slope.
	mesh.sample_partition_type = NavigationMesh.SAMPLE_PARTITION_MONOTONE
	mesh.region_merge_size = 0.0
	navigation.navigation_mesh = mesh
	if not await _bake(): return false
	# Choose the service door against published geometry before supplies or
	# restored actors can influence placement on a later visit.
	if not _add_links(saved.is_empty()): return false
	if profile_id == &"bunker":
		_place_alarms()
		_place_rain()
	if profile_id in [&"bunker", &"megashelter"]:
		facility = BunkerFacility.new()
		facility.name = "Facility"
		facility.sources = facility_sources
		add_child(facility)
	var rules := profile.content_rules
	var has_overprint := populate_content and rules != null and InteriorContentGenerator.holds_overprint(layout, monster_spawn_chance(rules.overprint_chance))
	if has_overprint:
		overprint_bed = Overprint.find_bed(self)
		has_overprint = overprint_bed != null
		if has_overprint: hide_bed(overprint_bed)
	if saved.has("actors"):
		# An existing empty interior stays empty. Never populate on reentry.
		content = saved.content.duplicate(true)
		if profile_id == &"bunker":
			for alarm in alarms:
				alarm.disabled = alarm.level in content.get("silenced_floors", [])
				if alarm.disabled: alarm.box.show_disabled()
			for level: int in content.powered_floors:
				generators[level].running = true
				_light_floor(level)
		_restore(saved.actors)
	else:
		content = BunkerContent.empty(profile_id)
		if populate_content and rules != null:
			if not InteriorContentGenerator.new(self).populate(content, facility_sources): return false
	watch_cargo()
	if profile_id == &"bunker" and network != null and not DispatchNetwork.station_of(instance_id).is_empty() and _powered():
		for level in generators.size():
			if generators[level].running: continue
			generators[level].running = true
			content.powered_floors.append(level)
			_light_floor(level)
			refresh_bunker_darkness(level)
	for actor in entities.get_children():
		if actor is Monster: actor.process_mode = Node.PROCESS_MODE_INHERIT
	# Its marks stay on the door frames even after it is gone.
	if has_overprint: OverprintTraces.of(self).furnish(self)
	_add_map()
	build_msec = Time.get_ticks_msec() - started
	print("INTERIOR_READY profile=%s seed=%d rooms=%d/%d floors=%d/%d build_ms=%d nav_ms=%d" % [profile_id, seed_value, rooms.size(), layout.target_rooms, InteriorLayout.floor_count(layout), layout.target_floors, build_msec, navigation_msec])
	return true

func is_opening_floor() -> bool:
	if profile_id != &"megashelter" or network == null: return false
	var opening := network.get_parent().get_node_or_null("Opening") as OpeningRun
	return opening != null and instance_id == opening.field.opening.id

func monster_spawn_chance(base: float) -> float:
	if network != null and StartRun.quiet(network.get_parent()):
		var field := network.field()
		if field != null and instance_id == field.opening.id: return 0.0
	return Difficulty.monster_chance(base)

func overprint_starts_awake() -> bool:
	return InteriorContentGenerator.overprint_awake(layout, profile.content_rules.overprint_awake_share)


## The lamps over the Overprint's bed are out. Power brings them back.
func hide_bed(bed: Transform3D) -> void:
	for index in rooms.size():
		var room := rooms[index]
		if room_contains(index, bed.origin + Vector3.UP * 0.3) and not BunkerLighting.is_dark(room) and room.room_id != &"stairs": BunkerLighting.darken(room)

## The jackpot is too heavy to come up quietly.
func watch_cargo() -> void:
	if content.cargo_id.is_empty(): return
	for actor in entities.get_children():
		if actor is Item and actor.persistent_id == content.cargo_id: actor.removing.connect(_on_cargo_lifted.bind(actor), CONNECT_ONE_SHOT)

func _on_cargo_lifted(item: Item) -> void:
	get_node("/root/Sfx").play(CARGO_SCRAPE, self, to_local(item.global_position))
	noise.emit_faint(item.global_position, noise.rules.cargo_loudness)
	cargo_lifted.emit(item.global_position)

## Whether the relay station this interior belongs to has power. Other sites have no say in it.
func _powered() -> bool:
	return network == null or network.online(DispatchNetwork.station_of(instance_id))

func bind_player(player: CharacterBody3D, field: WorldField, site_seed: int, entry_count: int) -> void:
	# Whoever joins someone down here finds the place as it stands.
	var here := Players.here(self)
	_visitors = _visitors.filter(func(other) -> bool: return is_instance_valid(other) and other != player and other in here)
	_visitors.append(player)
	if _visitors.size() > 1: return
	var rules := profile.content_rules
	if rules == null or rules.encounter_rates.is_empty():
		if not has_node("BlackApparitionEncounter"): BlackApparitionEncounter.attach_interior(self, field, site_seed, entry_count)
		return
	for actor in entities.get_children():
		if actor is BlackApparition or actor is Overprint: actor.bind_bunker_player(player, self)
		elif actor is Raker and actor.bunker_behavior != null: actor.bunker_behavior.clear_entry(actor, player.global_position)

func _start_floor_power(level: int) -> void:
	content.powered_floors.append(level)
	_light_floor(level)
	noise.emit_noise(generators[level].global_position, noise.rules.generator_loudness)
	floor_powered.emit(generators[level].global_position)
	refresh_bunker_darkness(level)

## Before the other hazards and the navigation bake. A staged interior may flood more rooms here.
func _place_floods() -> void:
	preload("res://world/instances/bunker_flood_placement.gd").furnish(self)

## After the bake, so the corridors keep their routes. A staged interior may insist on sensors here.
func _place_alarms() -> void:
	preload("res://world/instances/bunker_alarm_placement.gd").furnish(self)

## After the bake, when rays find the furniture. A staged interior may insist on rain here.
func _place_rain() -> void:
	preload("res://world/instances/bunker_rain_placement.gd").furnish(self)

func alarm_on(level: int) -> BunkerAlarm:
	for alarm in alarms:
		if alarm.level == level: return alarm
	return null

## The puddle or flooded room that wets these feet.
func water_at(feet: Vector3) -> Node3D:
	for hazard in hazards:
		if hazard.kind == BunkerHazard.Kind.WATER and hazard.wets(hazard.to_local(feet)): return hazard
	for flood in floods:
		if flood.wets(flood.to_local(feet)): return flood
	return null

func flood_in(index: int) -> BunkerFlood:
	for flood in floods:
		if flood.room_index == index: return flood
	return null

## The flooded room around a point, down to the bed of its pit.
func flood_at(point: Vector3) -> BunkerFlood:
	for flood in floods:
		if flood.contains(flood.to_local(point)): return flood
	return null

func _light_floor(level: int) -> void:
	var alarm := alarm_on(level)
	if alarm != null: alarm.powered = true
	for hazard in hazards:
		if hazard.kind == BunkerHazard.Kind.WATER and hazard.floor_index == level:
			hazard.powered = true
			hazard.advance()
	for room in rooms:
		if floor_at(room.global_position) == level and BunkerLighting.is_dark(room):
			BunkerLighting.restore_power(room, int(layout.seed), facility.settings.broken_lamp_chance)

func spawn_transform() -> Transform3D:
	return rooms[0].get_node("Walkway/Spawn").global_transform

func _seal(room: PoiRoom, socket: PoiDoorSocket) -> void:
	var holder := Node3D.new()
	holder.name = "Sealed_" + str(socket.socket_id)
	holder.transform = room.get_node("Collision").transform.affine_inverse() * room.socket_transform(socket)
	room.get_node("Collision").add_child(holder)
	# +Z faces inward. The whole wall slab stays in its own room.
	var body := StaticBody3D.new()
	body.name = "Support_0"
	body.position = Vector3(0, socket.opening.y * 0.5, 0.12)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(socket.opening.x, socket.opening.y, 0.24)
	shape.shape = box
	body.add_child(shape)
	holder.add_child(body)
	for path in socket.frame_nodes:
		var frame := socket.get_node_or_null(path)
		if frame != null: frame.queue_free()
	# Shelter finishes are batched in room coordinates with the adjacent walls.
	if profile_id == &"megashelter": return
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	visual.mesh = mesh
	visual.material_override = _room_material(room, "Wall", WALL)
	body.add_child(visual)
	var paint := MeshInstance3D.new()
	var panel := BoxMesh.new()
	panel.size = Vector3(socket.opening.x, 1.1, 0.012)
	paint.mesh = panel
	paint.material_override = _room_material(room, "Paint", preload("res://world/poi_kit/materials/bunker/olive.tres"))
	paint.position = Vector3(0, 0.7, 0.247)
	holder.add_child(paint)

func _room_material(room: PoiRoom, prefix: String, fallback: Material) -> Material:
	for node in room.get_node("Visuals").get_children():
		if node is MeshInstance3D and str(node.name).begins_with(prefix):
			var material: Material = node.get_active_material(0)
			if material != null: return material
	return fallback

func _add_exit() -> void:
	var marker: Marker3D = rooms[0].get_node("Walkway/Exit")
	exit_door = PoiEntrance.new()
	exit_door.name = "Exit"
	exit_door.transform = marker.global_transform
	add_child(exit_door)
	var markers: Array[Marker3D] = [marker]
	var pedestrian := rooms[0].get_node_or_null("Walkway/PedestrianExit") as Marker3D
	if pedestrian != null: markers.append(pedestrian)
	for target in markers:
		var opening: Vector2 = target.get_meta("opening", Vector2(2.35, 2.8))
		var shape := CollisionShape3D.new()
		shape.name = str(target.name) + "Interaction"
		var box := BoxShape3D.new()
		box.size = Vector3(opening.x, opening.y, 0.1)
		shape.shape = box
		exit_door.add_child(shape)
		shape.global_transform = target.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, opening.y*0.5, 0))

func _add_links(first_visit: bool) -> bool:
	match profile_id:
		&"megashelter":
			# Like the bunker branch, a floor with no valid door position stays enterable.
			_add_stair_access()
		&"megashelter_stairwell", &"bunker_stairwell":
			if not layout.has("stair_destination"):
				layout.stair_destination = str(InteriorProfiles.roll_stair_destination(int(layout.seed)))
			_add_marked_link(StringName(layout.stair_destination), ^"Walkway/BunkerExit", ^"Walkway/BunkerSpawn")
		&"bunker_dark_column_hall":
			_add_marked_link(&"bunker_stairwell", ^"Walkway/StairExit", ^"Walkway/StairSpawn")
		&"bunker":
			if first_visit:
				var access := BUNKER_STAIR_ACCESS.choose(self)
				if not access.is_empty(): layout.stair_access = access
			if layout.has("stair_access"):
				var room: PoiRoom = rooms[layout.stair_access.room]
				var socket := room.get_socket(StringName(layout.stair_access.socket))
				var pose := BUNKER_STAIR_ACCESS.add_door(room, socket)
				_add_link(&"bunker_stairwell", pose * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3)), BUNKER_STAIR_ACCESS.OPENING)
				link_return_transforms[&"bunker_stairwell"] = pose * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.08, 1.5))
	return true

func _add_marked_link(destination: StringName, door_path: NodePath, landing_path: NodePath) -> void:
	var marker := rooms[0].get_node(door_path) as Marker3D
	_add_link(destination, marker.global_transform, marker.get_meta("opening"))
	link_return_transforms[destination] = rooms[0].get_node(landing_path).global_transform

## Closed sockets that could take the stairs door, in seeded order.
func _stair_candidates() -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	for i in range(1, rooms.size()):
		for socket: PoiDoorSocket in rooms[i].get_node("DoorSockets").get_children():
			if InteriorLayout.used(layout, i, str(socket.socket_id)): continue
			var pose := rooms[i].socket_transform(socket) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.28))
			candidates.append({"room": rooms[i], "pose": pose})
	var rng := RandomNumberGenerator.new()
	rng.seed = ("megashelter-stair-access:v1:%d" % int(layout.seed)).sha256_text().substr(0, 15).hex_to_int()
	var order: Array[Dictionary] = []
	while not candidates.is_empty(): order.append(candidates.pop_at(rng.randi_range(0, candidates.size() - 1)))
	return order

func _add_stair_access() -> bool:
	var clearance := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 2.1, 1.5)
	clearance.shape = box
	clearance.collision_mask = 1
	var map := navigation.get_navigation_map()
	var space := get_world_3d().direct_space_state
	for candidate in _stair_candidates():
		var room: PoiRoom = candidate.room
		var pose: Transform3D = room.global_transform * candidate.pose
		clearance.transform = pose * Transform3D(Basis.IDENTITY, Vector3(0, 1.1, 1.05))
		if not space.intersect_shape(clearance, 1).is_empty(): continue
		var landing := pose * Vector3(0, 0, 1.5)
		var nearest := NavigationServer3D.map_get_closest_point(map, landing)
		if absf(nearest.y - landing.y) > 0.65 or Vector2(nearest.x - landing.x, nearest.z - landing.z).length() > 0.3: continue
		var path := NavigationServer3D.map_get_path(map, navigation_anchor(0), nearest, true)
		if path.size() < 2 or path[-1].distance_to(nearest) > 0.5: continue
		room.call("add_stair_access", candidate.pose)
		_add_link(&"megashelter_stairwell", pose * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.3)), Vector2(1.06, 2.32))
		link_return_transforms[&"megashelter_stairwell"] = pose * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.08, 1.5))
		return true
	return false

func _add_link(destination: StringName, pose: Transform3D, opening: Vector2) -> void:
	var door := PoiEntrance.new()
	door.name = "Link_" + str(destination)
	door.destination_id = destination
	door.transform = pose
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(opening.x, opening.y, 0.12)
	shape.shape = box
	shape.position = Vector3(0, opening.y*0.5, 0)
	door.add_child(shape)
	add_child(door)
	link_doors[destination] = door

func navigation_anchor(index: int) -> Vector3:
	var route := rooms[index].get_node("Walkway").get_child(0) as Marker3D
	return route.global_position

func room_contains(index: int, point: Vector3) -> bool:
	var room := rooms[index]
	return room.occupancy().grow(0.025).has_point(room.to_local(point))

func patrol_route(start: Vector3, other: int, target: int) -> PackedVector3Array:
	var goal := navigation_anchor(target)
	var path := NavigationServer3D.map_get_path(navigation.get_navigation_map(), start, goal, true)
	if path.is_empty() or path[-1].distance_to(goal) >= 1.0: return PackedVector3Array()
	var previous := start
	for point in path:
		var steps := maxi(1, ceili(previous.distance_to(point) / 0.25))
		for step in range(1, steps + 1):
			var sample := previous.lerp(point, float(step) / steps)
			if not room_contains(other, sample) and not room_contains(target, sample): return PackedVector3Array()
		previous = point
	return path

## A patrol never walks through a sensor's corridor, or it would keep setting the alarm off.
func patrol_neighbors(home: int, spawn: Vector3) -> Array[int]:
	var watched := func(index: int) -> bool: return alarms.any(func(alarm: BunkerAlarm) -> bool: return alarm.watches(index))
	if watched.call(home): return []
	return BunkerContent.patrol_neighbors(layout, home).filter(func(neighbor: int) -> bool:
		return not watched.call(neighbor) and not patrol_route(spawn, home, neighbor).is_empty() \
			and not patrol_route(navigation_anchor(neighbor), neighbor, home).is_empty())

func floor_at(point: Vector3) -> int:
	return clampi(roundi(-to_local(point).y / layout.floor_spacing), 0, InteriorLayout.floor_count(layout) - 1)

func dark_room_indices(floor_index: int) -> Array[int]:
	var result: Array[int] = []
	for index in rooms.size():
		var room := rooms[index]
		if BunkerLighting.is_dark(room) and floor_at(room.global_position) == floor_index:
			result.append(index)
	return result

func bunker_refuge(point: Vector3, bounds: AABB, player_position: Vector3) -> Variant:
	var candidates := dark_room_indices(floor_at(point))
	candidates.sort_custom(func(a: int, b: int) -> bool:
		var first := rooms[a].global_position.distance_squared_to(point)
		var second := rooms[b].global_position.distance_squared_to(point)
		return a < b if is_equal_approx(first, second) else first < second)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(layout.seed)
	var placement := ContentPlacement.new(self, rng)
	if player_position.is_finite():
		placement.occupied.append(AABB(player_position - Vector3(1.5, 0.3, 1.5), Vector3(3.0, 2.3, 3.0)))
	for index in candidates:
		var pose: Variant = placement.floor_pose(index, bounds, Vector3(0, bounds.position.y, 0), true)
		if pose != null: return pose
	return null

## A free corner of a room far from its doors, chosen as when monsters are first placed. Null when there is none.
func hidden_pose(index: int, monster: Node3D, bounds: AABB) -> Variant:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(layout.seed)
	var placement := ContentPlacement.new(self, rng)
	# Monsters have no physics layer for the placement to find.
	for other in entities.get_children():
		if other is CharacterBody3D and other != monster: placement.reserve(other.global_transform, bounds)
	return placement.floor_pose(index, bounds, Vector3.ZERO, true)

## Call after all fixture states on a floor have been applied.
func refresh_bunker_darkness(floor_index: int) -> void:
	for actor in entities.get_children():
		if actor is BlackApparition and actor.placed_in_bunker and floor_at(actor.global_position) == floor_index:
			actor.refresh_bunker_darkness()

func _bake() -> bool:
	if rebaking: return false
	rebaking = true
	var started := Time.get_ticks_msec()
	await get_tree().process_frame
	if cancelled:
		rebaking = false
		return false
	navigation.bake_navigation_mesh(true)
	while NavigationServer3D.is_baking_navigation_mesh(navigation.navigation_mesh):
		await get_tree().process_frame
		if cancelled or Time.get_ticks_msec() - started > build_timeout_ms:
			rebaking = false
			return false
	var region := navigation.get_region_rid()
	var before := NavigationServer3D.region_get_iteration_id(region)
	# Publish an immutable mesh, then wait for region AND map synchronization.
	navigation.navigation_mesh = navigation.navigation_mesh.duplicate()
	while NavigationServer3D.region_get_iteration_id(region) <= before or NavigationServer3D.region_get_bounds(region).size == Vector3.ZERO:
		await get_tree().physics_frame
		if cancelled or Time.get_ticks_msec() - started > build_timeout_ms:
			rebaking = false
			return false
	var probe := rooms[0].global_position
	while true:
		var map := navigation.get_navigation_map()
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point_owner(map,probe) == region and NavigationServer3D.map_get_closest_point(map,probe).distance_to(probe) < 1.0: break
		await get_tree().physics_frame
		if cancelled or Time.get_ticks_msec() - started > build_timeout_ms:
			rebaking = false
			return false
	navigation_msec = Time.get_ticks_msec() - started
	rebaking = false
	return _navigation_connected()

func _navigation_connected() -> bool:
	var map := navigation.get_navigation_map()
	var start := navigation_anchor(0)
	for i in rooms.size():
		var target := navigation_anchor(i)
		if NavigationServer3D.map_get_closest_point(map, target).distance_to(target) >= 1.0: return false
		if i == 0: continue
		var path := NavigationServer3D.map_get_path(map, start, target, true)
		if path.size() < 2 or path[-1].distance_to(target) >= 1.0: return false
	return true

func snapshot() -> Dictionary:
	var actors: Array[Dictionary] = []
	for actor in entities.get_children():
		var saved := WorldActorSnapshot.capture(actor)
		if not saved.is_empty(): actors.append(saved)
	return {"actors": actors, "layout": layout.duplicate(true), "explored": explored.duplicate(), "content": content.duplicate(true)}

func _restore(actors: Array) -> void:
	var restored: Array = []
	for data: Dictionary in actors:
		var actor := WorldActorSnapshot.restore(data, entities)
		if actor is Raker and data.has("raker_behavior"):
			var state: Dictionary = data.raker_behavior
			actor.configure_bunker_behavior(self, state.home, state.patrol, state.dormant)
			actor.bunker_behavior.revisited = true
		if actor is Monster: actor.process_mode = Node.PROCESS_MODE_DISABLED
		restored.append(actor)
	WorldActorSnapshot.restore_supports(actors, restored, self)
func _add_map() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	HUDVisibility.attach(layer)
	_map = preload("res://world/instances/interior_map.gd").new()
	_map.interior = self
	_map.position = Vector2(24,180)
	_map.size = Vector2(600,440)
	_map.hide()
	layer.add_child(_map)

func _process(delta: float) -> void:
	if _map == null: return
	_sample_time += delta
	if _sample_time < 0.2: return
	_sample_time = 0
	# Everyone here fills in the map. Its floor and marked room follow the one whose screen it is on.
	var mine := Players.local(self)
	for player in Players.all(self):
		if player.get_parent() != self: continue
		if player == mine: current_floor = clampi(roundi(-player.position.y/layout.floor_spacing),0,InteriorLayout.floor_count(layout)-1)
		var index := _room_of(player)
		if index < 0: continue
		if player == mine: current_room = index
		var id: String = layout.rooms[index].id
		if id not in explored: explored.append(id)
	if _map.visible: _map.queue_redraw()

func _room_of(player: Node3D) -> int:
	for i in rooms.size():
		var local := rooms[i].to_local(player.global_position)
		var bounds: AABB = InteriorLayout.definition(layout, i, profile).describe().bounds
		# Sample feet, not the below-floor origin; do not expand into another level.
		if bounds.has_point(local + Vector3.UP * 0.3): return i
	return -1

func _input(event: InputEvent) -> void:
	var mine := Players.local(self)
	if mine != null and (mine.get_viewport() != get_viewport() or mine.has_method("is_gameplay_input_blocked") and mine.is_gameplay_input_blocked()): return
	if not event is InputEventKey or not event.pressed or event.echo or _map == null: return
	if event.keycode == KEY_M:
		_map.visible = not _map.visible
		_map.floor_index = current_floor
		_map.queue_redraw()
	if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_map.floor_index = clampi(_map.floor_index + (-1 if event.keycode == KEY_PAGEUP else 1), 0, InteriorLayout.floor_count(layout)-1)
		_map.queue_redraw()
