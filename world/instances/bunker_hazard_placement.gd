extends RefCounted

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Fixtures := preload("res://world/instances/bunker_facility_placement.gd")
const STEAM := preload("res://world/poi_kit/hazards/steam_pipe.tscn")
const WATER := preload("res://world/poi_kit/hazards/broken_cable.tscn")
const WIRE := preload("res://world/poi_kit/hazards/hanging_wire.tscn")
const RUBBLE := preload("res://world/poi_kit/hazards/collapse.tscn")
const SETTINGS = BunkerHazard.SETTINGS


static func furnish(inside: Node3D) -> void:
	for link: Dictionary in inside.layout.collapses:
		var room: PoiRoom = inside.rooms[int(link.a)]
		var pose := room.transform * room.socket_transform(room.get_socket(link.sa))
		var hazard := RUBBLE.instantiate() as BunkerHazard
		hazard.transform = pose
		inside.navigation.add_child(hazard)
		_register(inside, hazard, int(link.a))
	for index in range(1, inside.rooms.size()):
		var room: PoiRoom = inside.rooms[index]
		if InteriorLayout.definition(inside.layout, index).role != &"ordinary": continue
		if inside.flood_in(index) != null: continue
		var rng := RandomNumberGenerator.new()
		rng.seed = ("bunker-hazards:%d:%s" % [inside.layout.seed, room.name]).sha256_text().substr(0, 15).hex_to_int()
		var draw := rng.randf()
		var scene: PackedScene
		if inside.floor_at(room.global_position) > 0 and draw < SETTINGS.water_chance:
			scene = WATER
		elif rng.randf() < SETTINGS.steam_chance: scene = STEAM
		elif rng.randf() < SETTINGS.wire_chance: scene = WIRE
		else: continue
		var hazard := scene.instantiate() as BunkerHazard
		# Optional furniture sometimes gives way, which keeps the wide floor hazards
		# about as common as they were before the rooms were filled.
		var fits := not _place(inside, room, hazard, rng).is_empty()
		if not fits and hazard.kind != BunkerHazard.Kind.WIRE and rng.randf() < SETTINGS.clearing_chance:
			fits = Furniture.make_way(room, _place.bind(inside, room, hazard, rng))
		if fits:
			_register(inside, hazard, index)
		else:
			hazard.free()


static func _register(inside: Node3D, hazard: BunkerHazard, index: int) -> void:
	inside.hazards.append(hazard)
	var room: PoiRoom = inside.rooms[index]
	hazard.configure(inside, inside.floor_at(room.global_position),
		("%d:%s:%d" % [inside.layout.seed, room.name, hazard.kind]).hash())


static func _place(inside: Node3D, room: PoiRoom, hazard: BunkerHazard, rng: RandomNumberGenerator) -> Array[AABB]:
	var geometry := Rules.room_geometry(room)
	var data := Rules.data_for(hazard)
	for slot in Rules.loot_slots(room):
		geometry.obstacles.append(slot.pose * AABB(Vector3(-slot.max_size.x/2, 0, -slot.max_size.z/2), slot.max_size))
	for fixture in room.get_node("Furnishings").get_children():
		if fixture is BunkerFacilityProp and fixture.kind == BunkerFacilityProp.Kind.PIPE:
			geometry.obstacles.append(fixture.drop_clearance(fixture.get_parent().transform * fixture.transform))
	# Rubble stands beside the rooms in the tree, so the room's geometry misses it.
	for other: BunkerHazard in inside.hazards:
		if other.kind == BunkerHazard.Kind.COLLAPSE:
			geometry.obstacles.append(room.transform.affine_inverse() * other.transform * Rules.data_for(other).bounds)
	var height := 1.0 if hazard.kind == BunkerHazard.Kind.STEAM else 0.0
	var poses := Fixtures.wall_poses(geometry, data, height)
	while not poses.is_empty():
		var pose: Transform3D = poses.pop_at(rng.randi_range(0, poses.size() - 1))
		if hazard.kind == BunkerHazard.Kind.WIRE:
			pose = pose.translated_local(Vector3(0, room.clear_height - data.bounds.end.y, 0.6))
		else:
			# The room's painted wainscot projects 13 mm from the structural wall.
			pose = pose.translated_local(Vector3.BACK * 0.013)
		if not Rules.placement_issues(data, pose, geometry, Fixtures.CONTACT, Fixtures.PENETRATION, Fixtures.FACING_TOLERANCE).is_empty(): continue
		# Leave a continuous walking strip around both sides and the roomward
		# face, so entering the effect is optional even in a dead-end room.
		var bypass := hazard.bypass_box(pose)
		var half := room.footprint * 0.5
		if bypass.position.x < -half.x or bypass.end.x > half.x or bypass.position.z < -half.y or bypass.end.z > half.y: continue
		if geometry.obstacles.any(func(box: AABB) -> bool: return box.intersects(bypass)): continue
		var effect := pose * hazard.exposure
		if geometry.doorways.any(func(door: Rules.Doorway) -> bool: return (door.pose * door.volume(0.0)).intersects(effect)): continue
		room.add_child(hazard)
		hazard.transform = pose
		return [bypass, pose * data.bounds]
	return []
