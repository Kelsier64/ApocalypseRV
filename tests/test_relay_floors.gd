extends SceneTree
## Real floors of a relay station: layout, routes, supplies, doors, daylight and breaks.
const Wait := preload("res://tests/support/test_wait.gd")
const DoorPassage := preload("res://tests/support/door_passage.gd")
var front := Vector3.ZERO ## In the front yard, before the pedestrian door.

var failures: Array[String] = []

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func run() -> void:
	_check_other_stations()
	for family: StringName in MegashelterPlan.FAMILIES: await _check_family(family)
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: relay floors: layout, routes, supplies, doors, daylight and breaks")
	quit(int(not failures.is_empty()))

func _check_family(family: StringName) -> void:
	var torn_seeds: Array[int] = []
	var outlines := {}
	var steel_rooms := {}
	for x in 24:
		var chosen := MegashelterPlan.seed_for(100 + x * 7, MegashelterPlan.FAMILIES.find(family))
		outlines[_outline(chosen, false)] = true
		_outline(chosen, true)
		for ruined: bool in [false, true]: steel_rooms[_steel_room(StationLayout.of(MegashelterPlan.generate(chosen, null, -1, ruined)))] = true
		if not StationLayout.of(MegashelterPlan.generate(chosen, null, -1, true)).torn.is_empty(): torn_seeds.append(chosen)
	check(outlines.size() > 20, "Stations of one family differ inside from seed to seed")
	check(steel_rooms.size() >= 4 and steel_rooms.has(&""), "The steel door stands in another room or on the landing from seed to seed")
	check(torn_seeds.size() > 12, "Most heavy ruins have storeys open to the sky")
	_check_supplies(torn_seeds[0])
	for index in 2: await _check_station(MegashelterPlan.seed_for(100 + index * 7, MegashelterPlan.FAMILIES.find(family)), false)
	for index in 2: await _check_station(torn_seeds[index], true)

## Checks one layout and returns what makes it different.
func _outline(chosen: int, ruined: bool) -> String:
	var plan := MegashelterPlan.generate(chosen, null, -1, ruined)
	var places := StationLayout.of(plan)
	var again := StationLayout.of(MegashelterPlan.generate(chosen, null, -1, ruined))
	var label := "Station %d%s: " % [chosen, " in ruins" if ruined else ""]
	check(places.rooms == again.rooms and places.solids == again.solids and places.passages == again.passages and places.steel == again.steel, label + "the seed reproduces its rooms and shell")
	var storeys := {}
	var purposes := {}
	for room in places.rooms:
		storeys[room.level] = storeys.get(room.level, 0) + 1
		purposes[room.purpose] = true
		check(not room.doors.is_empty(), label + "%s has a door" % room.id)
		for other in places.rooms:
			check(other == room or other.level != room.level or not room.rect.intersects(other.rect), label + "%s and %s do not overlap" % [room.id, other.id])
		if places.drums.is_empty(): check(room.torn == (room.level in places.torn or room.purpose == &"bridge" and places.bridge.torn), label + "only the storeys at the break are open")
	check(purposes.has(&"dispatch") and places.rooms.any(func(room: Dictionary) -> bool: return room.level == 0 and str(room.purpose).begins_with("common_hall")), label + "the ground floor keeps its hall and its dispatch room")
	var upper := storeys.keys().filter(func(level: int) -> bool: return level > 0)
	check(upper.size() >= 2 and upper.size() <= 4 + places.torn.size(), label + "two to four storeys can be entered above, plus the break")
	for level in upper: check(storeys[level] <= (4 if places.bridge.is_empty() or level != places.bridge.level else 7), label + "storey %d stays a few large rooms" % level)
	for level in places.torn: check(level <= places.exit_level and level in upper, label + "the break is reached from the stairs")
	if not ruined: check(places.torn.is_empty() and places.passages.size() == (2 if places.bridge.is_empty() and places.terrace.is_empty() and places.hoist.is_empty() else 3), label + "an intact station leads to its roof, and to a balcony, a terrace or a loading bay on the way")
	if MegashelterPlan.FAMILIES[plan.family] == &"topheavy": _check_hoist(plan, places, label)
	if not places.drums.is_empty(): _check_silos(places, label)
	if not places.bridge.is_empty():
		var spans := places.rooms.filter(func(room: Dictionary) -> bool: return room.purpose == &"bridge")
		check(spans.size() == 1 and spans[0].doors.size() >= 2 and places.stairs.size() == 2 and places.stairs.all(func(flight: Dictionary) -> bool: return places.bridge.level in flight.doors), label + "a bridge joins the stairs of both towers")
		check(places.balconies.is_empty() == places.bridge.torn, label + "a whole bridge has its balcony")
		check(places.rooms.any(func(room: Dictionary) -> bool: return room.level == 0 and room.purpose not in [&"common_hall", &"dispatch", &"reception"]), label + "the ground floor has a function room")
	check(places.cuts().size() <= 32, label + "the shell shader has room for every cut")
	# What the break draws inside runs on through these, and through nothing else.
	var torn := places.rooms.filter(func(room: Dictionary) -> bool: return room.torn).map(StationLayout.box_of)
	check(places.cuts().slice(0, torn.size()) == torn, label + "the torn rooms lead the cuts")
	return str(places.rooms.map(func(room: Dictionary) -> Array: return [room.purpose, room.level, room.rect]))

## The bay opens off a storey, and nothing but air is under its hatch.
func _check_hoist(plan: Dictionary, places: StationLayout, label: String) -> void:
	check(not places.hoist.is_empty(), label + "the overhang has its loading bay")
	if places.hoist.is_empty(): return
	check(places.hoist.level in places.stairs[0].doors and places.hoist.level not in places.torn, label + "the bay is reached through a whole storey")
	check(places.rooms.any(func(room: Dictionary) -> bool: return room.level == 0 and room.purpose not in [&"common_hall", &"dispatch", &"reception"]), label + "the ground floor has a function room")
	var hatch := AABB(places.bay() + Vector3(StationLayout.HATCH.position.x, 0, StationLayout.HATCH.position.y), Vector3(StationLayout.HATCH.size.x, 0.1, StationLayout.HATCH.size.y))
	var drop := hatch
	drop.position.y = 10.0
	drop.size.y = hatch.position.y - 12.0
	check(not plan.collision_boxes.any(func(box: AABB) -> bool: return box.intersects(drop)), label + "the hatch hangs free over the yard")
	var block: AABB = plan.volumes[1]
	check(block.position.x < hatch.position.x and block.end.x > hatch.end.x and block.end.z > hatch.end.z, label + "the hatch is under the overhang")

## Round rooms fill the drums, and the break opens the one that burst.
func _check_silos(places: StationLayout, label: String) -> void:
	var circles := places.rooms.filter(func(room: Dictionary) -> bool: return room.has("round"))
	check(circles.size() >= 3 and circles.any(func(room: Dictionary) -> bool: return room.level == 0), label + "round rooms lead off the hall and the storeys above")
	for room: Dictionary in circles:
		check(places.drums.any(func(drum: Dictionary) -> bool: return drum.at == room.rect.get_center() and drum.inner == room.round and (room.level * StationLayout.RISE + room.clear) < drum.height), label + "%s fits into its drum" % room.id)
		check(room.doors.all(func(door: Dictionary) -> bool: return door.at == 0.0), label + "the doors of %s stand where its wall is flat" % room.id)
	for level in places.torn: check(places.rooms.filter(func(room: Dictionary) -> bool: return room.torn and room.level == level).size() == 1, label + "the burst drum is open on storey %d" % level)
	check(places.rooms.all(func(room: Dictionary) -> bool: return not room.torn or room.has("round") and room.level in places.torn), label + "the halls beside the burst drum are whole")
	if places.bin.is_empty(): return
	var deep: Dictionary = circles.filter(func(room: Dictionary) -> bool: return room.purpose == &"bin")[0]
	for level in places.bin.levels: check(deep.doors.any(func(door: Dictionary) -> bool: return door.up == level * StationLayout.RISE), label + "storey %d opens onto a gallery in the empty silo" % level)
	check(deep.doors.any(func(door: Dictionary) -> bool: return door.up == 0.0), label + "the empty silo can be entered at its foot")

## The use of the room with the steel door to the underground, or nothing for the landing.
func _steel_room(places: StationLayout) -> StringName:
	var label := "Steel door of %s: " % places.steel.origin
	var found := places.rooms.filter(func(room: Dictionary) -> bool: return room.has("steel"))
	var inside := Vector2i(floori(places.steel.origin.x), floori(places.steel.origin.z))
	check(found.size() <= 1, label + "there is one")
	if found.is_empty():
		check(places.stairs[0].rect.has_point(inside), label + "it is on the lowest landing")
		return &""
	var room: Dictionary = found[0]
	check(room.level == 0 and room.purpose != &"dispatch" and room.rect.has_point(inside), label + "it stands in its room on the ground floor")
	var behind := places.steel * Vector3(0, 1, -2.5)
	for other in places.rooms:
		check(other.level != 0 or not other.rect.has_point(Vector2i(floori(behind.x), floori(behind.z))), label + "it does not seem to lead into %s" % other.id)
	return room.purpose

## Nothing stands in the way of the steel door.
func _check_steel(station: ModularMegashelter, places: StationLayout, label: String) -> void:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = BoxShape3D.new()
	query.shape.size = Vector3(1.0, 2.0, 1.7)
	query.transform = station.transform * places.steel.translated_local(Vector3(0, 1.15, 1.0))
	query.collision_mask = 1
	query.exclude = [station.get_node("Entrance").get_rid()]
	check(root.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), label + "the way to the steel door is free")
	check(station.floors.find_children("StairDoor", "", true, false).size() == 1, label + "one steel door is built")
	check(station.get_node("Entrance").position.distance_to(places.steel.origin) < 0.5, label + "the entrance is at the steel door")

## Every family has real floors, but the opening station keeps the instanced ground floor.
func _check_other_stations() -> void:
	for family in MegashelterPlan.FAMILIES.size():
		var plan := MegashelterPlan.generate(MegashelterPlan.seed_for(5, family))
		check(StationLayout.supports(plan), "Stations of every silhouette have real floors")
		plan.instanced = true
		check(StationLayout.of(plan) == null, "The opening station keeps its instance")

func _check_supplies(chosen: int) -> void:
	var counts: Array[int] = []
	for ruined in [false, true]:
		var made: Array = []
		for round in 2:
			var floors := StationFloors.prepare(MegashelterPlan.generate(chosen, null, -1, ruined))
			made.append(floors.goods.duplicate(true))
			floors.free()
		check(made[0] == made[1], "Supplies of a station repeat with its seed")
		counts.append(made[0].size())
	check(counts.min() > 0, "Every station holds supplies")

func _check_station(chosen: int, ruined: bool) -> void:
	var label := "Station %d%s: " % [chosen, " in ruins" if ruined else ""]
	var plan := MegashelterPlan.generate(chosen, null, -1, ruined)
	var places := StationLayout.of(plan)
	front = Vector3(plan.access_point.x + StationLayout.ENTRY_X, 0.1, plan.depth * 0.5 + 10.0)
	var station := POIConfig.instantiate_site({"definition_id": "modular_megashelter", "seed": chosen, "exterior_plan": plan}) as ModularMegashelter
	root.add_child(station)
	var yard := StaticBody3D.new()
	var ground := CollisionShape3D.new()
	ground.shape = BoxShape3D.new()
	ground.shape.size = Vector3(30, 1, 30)
	ground.position = Vector3(plan.access_point.x, -0.5, plan.depth * 0.5 + 16.0)
	yard.add_child(ground)
	station.add_child(yard)
	for frame in 3: await physics_frame
	_check_steel(station, places, label)
	_check_doors(station, label)
	await _check_push(station, label)
	var shut_off: PackedStringArray = await DoorPassage.blocked(self, station)
	check(shut_off.is_empty(), label + "a person gets past every open door: %s" % ", ".join(shut_off))
	_check_fog(station, places, label)
	_check_leaves(station, label)
	_check_shelter(station, places, label)
	var leaves := station.floors.find_children("Leaf", "CollisionObject3D", true, false)
	for leaf: CollisionObject3D in leaves: leaf.collision_layer = 0
	var mesh := NavigationMesh.new()
	mesh.agent_radius = 0.5
	mesh.agent_height = 2.0
	mesh.agent_max_climb = 0.25
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, station)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	station.add_child(region)
	var map := region.get_navigation_map()
	check(await Wait.until(self, func() -> bool: return NavigationServer3D.map_get_closest_point(map, front).distance_to(front) < 1.0, 20000, true), label + "the navigation is ready")
	var goals := {"the steel door": station.get_node("ReturnPoint").position}
	for room in places.rooms:
		var middle := Rect2(room.rect).get_center()
		goals[room.id] = Vector3(middle.x, room.level * StationLayout.RISE + 0.1, middle.y)
	if places.torn.is_empty(): goals["the roof"] = Vector3(Rect2(places.stairs[-1].rect).get_center().x, places.exit_level * StationLayout.RISE + 0.3, places.stairs[-1].rect.end.y + 8)
	if places.terrace.has("at"): goals["the terrace"] = places.terrace.at + Vector3(0, 0.3, 6)
	if not places.bin.is_empty():
		var drum: Dictionary = places.drums[places.bin.drum]
		for level: int in places.bin.levels: goals["the gallery on storey %d" % level] = Vector3(drum.at.x + (drum.inner - 1.3) * sqrt(0.5), level * StationLayout.RISE + 0.1, drum.at.y + (drum.inner - 1.3) * sqrt(0.5))
	for at in places.balconies: goals["the balcony"] = at + Vector3(0, 0.1, 1.6)
	if not places.hoist.is_empty():
		goals["the end of the loading bay"] = places.bay() + Vector3(0, 0.1, StationLayout.HOIST.z - 2.0)
		var over := station.to_global(places.bay() + Vector3(0, 1.5, StationLayout.HATCH.get_center().y))
		var fall := root.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(over, over + Vector3.DOWN * 60.0, 1))
		check(not fall.is_empty() and fall.position.y < 10.0, label + "what goes through the hatch falls into the yard")
	for goal in goals:
		for back in [false, true]: # Nobody is trapped up there either.
			var from: Vector3 = goals[goal] if back else front
			var to: Vector3 = front if back else goals[goal]
			var wanted := NavigationServer3D.map_get_closest_point(map, to)
			var path := NavigationServer3D.map_get_path(map, from, to, true)
			check(not path.is_empty() and path[-1].distance_to(wanted) < 2.0 and absf(path[-1].y - to.y) < 1.2, label + "a way leads %s %s" % ["back from" if back else "to", goal])
	if not places.torn.is_empty(): _check_collapse(station, places, map, label)
	station.free()
	for frame in 8: await physics_frame

## The leaves of a torn room are whole: a hole in one shines into the dark room behind it.
func _check_leaves(station: ModularMegashelter, label: String) -> void:
	for inside: bool in [true, false]:
		station.floors._look_from(inside)
		for door: StationDoor in station.floors.find_children("*", "StationDoor", true, false):
			for visual: MeshInstance3D in door.find_children("*", "MeshInstance3D", true, false):
				check(not "#define RUINED" in visual.get_active_material(0).shader.code, label + "%s is whole" % station.floors.get_path_to(door))
			if inside: check(_fogged(door).is_empty(), label + "%s keeps the fog out of the dark" % station.floors.get_path_to(door))

func _check_doors(station: ModularMegashelter, label: String) -> void:
	var space := root.get_world_3d().direct_space_state
	var doors := station.floors.find_children("*", "StationDoor", true, false)
	check(doors.size() > 3, label + "rooms can be shut")
	for door: StationDoor in doors:
		var middle := door.to_global(Vector3(0.15, 1.2, 0))
		var ray := PhysicsRayQueryParameters3D.create(middle + door.global_basis.z * 0.6, middle - door.global_basis.z * 0.6)
		check(space.intersect_ray(ray).is_empty() == door.open, label + "a shut door blocks the way and an open one does not")

## A door is pushed open from both sides, and never comes toward whoever opens it.
func _check_push(station: ModularMegashelter, label: String) -> void:
	var person := Node3D.new()
	station.add_child(person)
	var picks := {}
	for door: StationDoor in station.floors.find_children("*", "StationDoor", true, false):
		if not door.open: picks[door.size.x > 2.0] = door
	check(picks.size() == 2, label + "there are doors with one leaf and with two")
	for door: StationDoor in picks.values():
		var leaves := door.find_children("Leaf", "CollisionObject3D", true, false)
		for side: float in [1.0, -1.0]:
			person.global_position = door.to_global(Vector3(0, 0, side))
			door.use(person)
			await create_timer(StationDoor.TIME + 0.1).timeout
			for leaf: Node3D in leaves:
				var middle: Node3D = leaf.find_children("*", "CollisionShape3D", true, false)[0]
				check(door.to_local(middle.global_position).z * side < -0.3, label + "a pushed door swings away")
			door.use(person)
			await create_timer(StationDoor.TIME + 0.1).timeout
			check(not door.open, label + "a door can be shut again")
	person.free()

## Nothing in a dark room takes the distance fog, which would make it glow from afar.
func _check_fog(station: ModularMegashelter, places: StationLayout, label: String) -> void:
	for index in station.floors.rooms.size():
		if places.rooms[index].torn: continue
		var room: PoiRoom = station.floors.rooms[index]
		check(_fogged(room).is_empty(), label + "%s keeps the fog out: %s" % [room.name, _fogged(room)])
	var hall: Dictionary = places.rooms.filter(func(room: Dictionary) -> bool: return str(room.purpose).begins_with("common_hall"))[0]
	var middle := Rect2(hall.rect).get_center()
	for path: String in ["res://props/battery.tscn", "res://props/flashlight.tscn", "res://enemies/raker.tscn"]:
		var guest: Node3D = load(path).instantiate()
		guest.process_mode = Node.PROCESS_MODE_DISABLED
		if guest is RigidBody3D: guest.freeze = true
		station.add_child(guest)
		guest.position = front
		station.floors._dry_guests()
		var before := _fogged(guest)
		check(not before.is_empty(), label + "%s stands in the fog outdoors" % path)
		guest.position = Vector3(middle.x, 1.0, middle.y)
		station.floors._dry_guests()
		check(_fogged(guest).is_empty(), label + "%s loses the fog indoors" % path)
		guest.position = front
		station.floors._dry_guests()
		check(_fogged(guest) == before, label + "%s takes the fog back outdoors" % path)
		guest.free()

func _fogged(top: Node) -> Array:
	var result := []
	for visual: MeshInstance3D in top.find_children("*", "MeshInstance3D", true, false):
		if visual.mesh == null: continue
		for surface in visual.mesh.get_surface_count():
			var material := visual.get_active_material(surface)
			var clear: bool = material.disable_fog if material is BaseMaterial3D else material is ShaderMaterial and "fog_disabled" in material.shader.code
			if material != null and not clear: result.append("%s:%d" % [visual.name, surface])
	return result

## Rooms and stairs are indoors. The roof and the break are not.
func _check_shelter(station: ModularMegashelter, places: StationLayout, label: String) -> void:
	var shades := station.floors.get_children().filter(func(node: Node) -> bool: return node is ReflectionProbe)
	for room in places.rooms:
		var middle := Rect2(room.rect).get_center()
		var inside := Vector3(middle.x, room.level * StationLayout.RISE + 1.0, middle.y)
		# On the building itself: one that hides with its room lets daylight in until it has been drawn.
		check(shades.any(func(shade: ReflectionProbe) -> bool: return AABB(shade.position - shade.size * 0.5, shade.size).has_point(inside)) == (not room.torn), label + "daylight stays out of %s only if it is whole" % room.id)
		check(station.floors.contains(Vector3(middle.x, room.level * StationLayout.RISE + 1.0, middle.y)) == (not room.torn), label + "%s is %s" % [room.id, "open to the sky" if room.torn else "indoors"])
		check(StationFloors.holding(station, Vector3(middle.x, room.level * StationLayout.RISE + 1.0, middle.y)) == station.floors, label + "what lies in %s belongs to the station" % room.id)
	check(not station.floors.contains(front), label + "the front yard is outdoors")
	check(StationFloors.holding(station, front + Vector3(0, 0, 30)) == null, label + "what lies on the road belongs to its own tile")

## The collapse stopped on the lowest open floor, so a fall ends where a way leads back.
func _check_collapse(station: ModularMegashelter, places: StationLayout, map: RID, label: String) -> void:
	var bite := places.broken
	var base := places.torn[0] * StationLayout.RISE + StationLayout.LIFT
	check(is_equal_approx(bite.floor, base), label + "the collapse ends on the lowest open floor")
	var space := root.get_world_3d().direct_space_state
	var back := 0
	var lost := 0
	for x in range(floori(bite.at.x - bite.size.x), ceili(bite.at.x + bite.size.x)):
		for z in range(floori(bite.at.z - bite.size.z), ceili(bite.at.z + bite.size.z)):
			var top := Vector3(x + 0.5, base + 1.2, z + 0.5)
			if MegashelterRuin.distance([bite] as Array[Dictionary], top) > 0.0: continue
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 30.0))
			if hit.is_empty() or hit.normal.y < 0.7: continue
			if not station.exterior_plan.volumes.any(func(volume: AABB) -> bool: return Rect2(volume.position.x, volume.position.z, volume.size.x, volume.size.z).has_point(Vector2(top.x, top.z))) and not station.exterior_plan.rounds.any(func(drum: Vector3) -> bool: return Vector2(top.x - drum.x, top.z - drum.y).length() < drum.z): continue # Out of the building.
			var path := NavigationServer3D.map_get_path(map, hit.position, front, true)
			if not path.is_empty() and path[-1].distance_to(front) < 2.0: back += 1
			else: lost += 1
	# A few spots lie behind a parapet, which a monster cannot cross and a person can jump.
	check(back > 20 and lost <= back * 0.1, label + "a fall in the break ends where a way leads back (%d of %d)" % [back, back + lost])
