extends Node3D
class_name StationFloors
## The rooms of a relay station, standing in the streamed world inside its shell.
## Takes the place of a PoiInterior for the RelayStation that runs them. Only the
## steel door on the ground floor leads to another World3D.
const Room := preload("res://world/megashelter/station_room.gd")
const RoundRoom := preload("res://world/megashelter/station_round_room.gd")
const Shaft := preload("res://world/megashelter/station_shaft.gd")
const Passage := preload("res://world/megashelter/station_passage.gd")
const Balcony := preload("res://world/megashelter/station_balcony.gd")
const Hoist := preload("res://world/megashelter/station_hoist.gd")
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Placement := preload("res://world/instances/interior_content_placement.gd")
const DISPATCH := preload("res://world/poi_kit/rooms/megashelter/dispatch_large.tscn")
const CAMP := "res://world/instances/megashelter_room_furniture.gd"
const CONTENT := "res://world/instances/catalog/megashelter/content.tres"
const INDOOR_EYES := preload("res://world/instances/interior_dark_adaptation.tres")
const RUIN_SUPPLIES := 1.5 ## An abandoned station holds more.
const NEAR := 26.0 ## The rooms are shown this close to the building.
const NEWCOMERS := 4 ## Items and monsters changed in one go.
const LEVELS_SEEN := 1.6 ## Storeys above and below the camera.
const DEEP_SEEN := 9.0 ## From further off, no other storey shows through the door to an empty silo.
const LARGE := 220 ## Square metres from which a room takes the large furniture plan.

var layout := {"seed": 0, "rooms": []}
var instance_id := ""
var station: RelayStation
var rooms: Array[PoiRoom] = [] ## Everything with a use; stairs and passages stay out.
var entities: Node3D:
	get: return WorldEntities.get_container(self)
var goods: Array[Dictionary] = []
var repair: Array[Dictionary] = [] ## Of the opening station, what gets the RV going.
var places: StationLayout
var _dispatch: PoiRoom
var _stairs: Array[PoiRoom] = []
var _shown: Array[Dictionary] = [] ## {node, low, high, always}
var _bounds := AABB()
var _boxes: Array[AABB] = []
var _deep := AABB() ## The empty silo.
var _curves: Array[float] = [] ## The radius of each that is the box around a round room.
var _mouths: Array[Dictionary] = [] ## Doors to the outside: {door, level}
var _indoor := {}
static var _dried := {}
static var _guard := Mutex.new()
## Held from the first station on. As constants they would tie this script into a loading cycle.
static var _camp: GDScript
static var _content: InteriorContentRules
var _clock := 0.0
var _present := false
var _visits := 0
var _encounter: BlackApparitionEncounter
var _lit_stairs := true
var _inside := false ## The camera stands in a whole room.
var _eyes: NightVisionEffect
var _guests := {} ## Item or monster in a whole room -> what it wore before.
var moving_in := false ## The rooms still come in; open() starts the station after the last one.

## Runs off the scene tree, so a worker can do it.
static func prepare(plan: Dictionary) -> StationFloors:
	var floors := StationFloors.new()
	floors.name = "Floors"
	floors._assemble(plan)
	return floors

func _assemble(plan: Dictionary) -> void:
	_guard.lock()
	if _camp == null: _camp = load(CAMP)
	if _content == null: _content = load(CONTENT)
	_guard.unlock()
	places = StationLayout.of(plan)
	position.y = StationLayout.LIFT
	layout.seed = plan.seed
	for data in places.rooms: _build_room(data, plan)
	for flight in places.stairs: _build_stairs(flight)
	for passage in places.passages:
		var way := Passage.new()
		way.name = "Passage%d" % places.passages.find(passage)
		var climb: float = passage.get("rise", 0.0)
		way.assemble_passage(passage.size, climb)
		_place(way, passage.at, false, passage.hinge)
		var door := _hang(way, Transform3D(Basis.IDENTITY, Vector3(0, climb * passage.hinge / passage.size.z, passage.hinge)), Vector2(passage.size.x, passage.size.y - climb), false)
		_lead_through(way, passage.size.z, climb)
		_mouths.append({"door": door, "level": passage.at.y})
	for at in places.balconies:
		var bay := Balcony.new()
		bay.name = "Balcony"
		bay.assemble_balcony(StationLayout.BALCONY)
		_place(bay, at + Vector3(0, 0, StationLayout.BALCONY.z * 0.5), true)
	if not places.hoist.is_empty():
		var bay := Hoist.new()
		bay.name = "Hoist"
		bay.assemble_bay(StationLayout.HOIST, StationLayout.HATCH)
		_place(bay, places.bay() + Vector3(0, 0, StationLayout.HOIST.z * 0.5), true)
	_stock(plan)
	_indoor.clear()

func _build_stairs(flight: Dictionary) -> void:
	var middle := Rect2(flight.rect).get_center()
	var last: bool = flight == places.stairs[-1]
	for level in range(flight.low, flight.high + 1):
		var storey := Shaft.new()
		storey.name = "Stairs%d%s" % [level, "" if flight.low == 0 else "Far"]
		var top: bool = level == flight.high
		var door := StationLayout.DOOR if level in flight.doors else Vector2.ZERO
		if top and last and places.torn.is_empty(): door = Vector2(1.6, 2.6)
		storey.assemble_storey(level == flight.low, top, door)
		var at := Vector3(middle.x, level * StationLayout.RISE, middle.y)
		if level == 0 and not places.rooms.any(func(data: Dictionary) -> bool: return data.has("steel")): _add_steel_door(storey, at)
		_place(storey, at, false)
		_stairs.append(storey)
		if door == StationLayout.DOOR: _hang(storey, Transform3D(Basis.IDENTITY, Vector3(0, 0, StationLayout.SHAFT.y * 0.5)), door, level == 0)
	_shade(StationLayout.shaft_box(flight))

func _add_steel_door(room: PoiRoom, at: Vector3) -> void:
	room.call("add_stair_access", Transform3D(places.steel.basis, places.steel.origin - at - Vector3(0, StationLayout.LIFT, 0)))

## The way is too narrow for the walking radius of the baked mesh. A strip of its own
## keeps a monster inside on course, and short links join it to the floors at both ends.
func _lead_through(way: PoiRoom, length: float, climb: float) -> void:
	const HALF := 0.15
	const STEPS: Array[float] = [0.45, 1.2] ## From the strip onto the baked mesh; the nearest one that holds is used.
	var strip := NavigationMesh.new()
	strip.vertices = PackedVector3Array([Vector3(-HALF, 0.1, 0), Vector3(HALF, 0.1, 0), Vector3(HALF, climb + 0.1, length), Vector3(-HALF, climb + 0.1, length)])
	strip.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region := NavigationRegion3D.new()
	region.name = "Way"
	region.navigation_mesh = strip
	way.add_child(region)
	for outer: bool in [false, true]:
		for step in STEPS:
			var link := NavigationLink3D.new()
			var end := Vector3(0, (climb if outer else 0.0) + 0.1, length if outer else 0.0)
			link.start_position = end
			link.end_position = end + Vector3(0, 0, step if outer else -step)
			way.add_child(link)

func _build_room(data: Dictionary, plan: Dictionary) -> void:
	var middle := Rect2(data.rect).get_center()
	var at := Vector3(middle.x, data.level * StationLayout.RISE, middle.y)
	var room: PoiRoom
	if data.purpose == &"dispatch":
		room = DISPATCH.instantiate()
		var side: int = data.doors[0].side
		room.rotation.y = [PI, PI * 0.5, 0.0, -PI * 0.5][side]
		at += room.basis * Vector3(0, 0, data.rect.size.x * 0.5 - room.footprint.y * 0.5)
		_dispatch = room
	else:
		room = RoundRoom.new() if data.has("round") else Room.new()
		var large: bool = data.rect.get_area() >= LARGE and mini(data.rect.size.x, data.rect.size.y) >= 12
		room.assemble(data, "_large" if large and data.purpose != &"reception" else "")
		if data.has("steel"): _add_steel_door(room, at)
	room.name = data.id
	_place(room, at, data.torn)
	rooms.append(room)
	layout.rooms.append({"id": data.id, "definition": str(room.room_id), "content_version": 1})
	if room == _dispatch: return
	_furnish(room, data, plan)
	if data.torn:
		var bites: Array[Dictionary] = []
		bites.assign(plan.ruin.bites)
		room.tear(bites, at, data.level)
	for index in data.doors.size():
		var door: Dictionary = data.doors[index]
		if not door.leaf: continue
		var angle := -PI * 0.5 * int(door.side)
		var half := room.footprint * 0.5
		if data.has("round"): half = Vector2.ONE * float(data.round)
		var pose := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
		pose.origin = pose.basis * Vector3(door.at, door.get("up", 0.0), -(half.y if int(door.side) % 2 == 0 else half.x))
		_hang(room, pose, StationLayout.DOOR, ("leaf:%d:%s" % [plan.seed, data.id]).hash() % 3 == 0)

func _place(room: PoiRoom, at: Vector3, torn: bool, deep := 0.0) -> void:
	room.position = at
	add_child(room)
	if not torn and deep == 0.0: _keep_out_fog(room)
	var size := Vector3(room.footprint.x, room.clear_height, deep if deep > 0.0 else room.footprint.y)
	var curve: float = room.radius if room is RoundRoom else 0.0
	if curve > 0.0: size = Vector3(curve * 2.0, size.y, curve * 2.0)
	var box := room.transform * AABB(Vector3(-size.x * 0.5, 0, 0 if room.get_script() == Passage else -size.z * 0.5), size)
	if curve > 0.0 and room.function_id == "bin": _deep = box
	_boxes.append(box)
	_curves.append(curve)
	_bounds = box if _bounds.size == Vector3.ZERO else _bounds.merge(box)
	_shown.append({"node": room, "low": box.position.y, "high": box.end.y, "torn": torn, "always": torn or deep > 0.0})
	if torn: return
	# The stairs are one room, and a passage ends at the leaf of its door, whose far side stands in daylight.
	if curve > 0.0: # Boxes that fill the circle and stay within the wall of the drum.
		for part: Vector2 in [Vector2(1.0, 0.6), Vector2(0.6, 1.0), Vector2(0.8, 0.8)]:
			_shade(AABB(box.get_center() - Vector3(part.x * curve, size.y * 0.5 + 0.25, part.y * curve), Vector3(part.x * curve * 2.0, size.y + 0.5, part.y * curve * 2.0)))
	elif room.get_script() != Shaft: _shade(AABB(box.position - Vector3(0.15, 0.25, 0.15), box.size + Vector3(0.3, 0.5, 0.15 if deep > 0.0 else 0.3)))
	_clear_air(room, size)

func _hang(room: PoiRoom, pose: Transform3D, opening: Vector2, ajar: bool) -> StationDoor:
	var door := StationDoor.new()
	door.name = "Door%d" % room.get_child_count()
	door.setup(opening, room.leaf_material, ajar)
	door.transform = pose
	room.add_child(door)
	return door

## Daylight and weather end at the walls. The outdoor ambient light and the fog
## belong to the whole world, so a probe and a fog volume take them out of the rooms.
## A probe takes some frames from when it is first in view until it works. It hangs on the
## building, not on a room that stays hidden, so it is ready before anyone gets inside.
func _shade(box: AABB) -> void:
	var probe := ReflectionProbe.new()
	probe.name = "Shade%d" % get_child_count()
	probe.position = box.get_center()
	probe.size = box.size
	probe.interior = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color.BLACK
	probe.ambient_color_energy = MegashelterInteriorLighting.AMBIENT_ENERGY
	probe.intensity = 0.0
	probe.cull_mask = 0
	probe.blend_distance = 0.02
	# The dark adaptation compares with a view of everything lit, which has to keep its light.
	probe.layers = NightVisionEffect.LIGHT_LAYER
	add_child(probe)

func _clear_air(room: PoiRoom, size: Vector3) -> void:
	if not ForestFog.supported(): return
	var air := FogVolume.new()
	air.name = "ClearAir"
	air.position = Vector3(0, size.y * 0.5, size.z * 0.5 if room.get_script() == Passage else 0.0)
	air.size = size + Vector3(0.2, 0.2, 0.2)
	if room is RoundRoom: air.shape = RenderingServer.FOG_VOLUME_SHAPE_CYLINDER
	var clear := FogMaterial.new()
	clear.density = -1.0
	clear.edge_fade = 0.01
	air.material = clear
	room.add_child(air)

## The distance fog would lay a grey veil over the far end of a dark hall.
func _keep_out_fog(room: Node3D) -> void:
	for visual: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		if visual.material_override != null:
			visual.material_override = _dry(visual.material_override)
			continue
		if visual.mesh == null: continue
		for surface in visual.mesh.get_surface_count():
			var own := visual.get_surface_override_material(surface)
			var material := own if own != null else visual.mesh.surface_get_material(surface)
			if material != null: visual.set_surface_override_material(surface, _dry(material))

## The machines hold on to the materials they made, so those change where they are.
## The RV wears some of the imported ones, which are copied.
func _clear_fog(room: Node3D, chunk: ChunkGenerator) -> void:
	for visual: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		if visual.mesh == null: continue
		if chunk != null and chunk.slice_exhausted(): await chunk._pause()
		for surface in visual.mesh.get_surface_count():
			var material := visual.get_active_material(surface)
			if material == null: continue
			if not material.resource_path.is_empty():
				if visual.material_override != null: visual.material_override = _dry(material)
				else: visual.set_surface_override_material(surface, _dry(material))
			elif material is BaseMaterial3D: material.disable_fog = true
			elif material is ShaderMaterial and not "fog_disabled" in material.shader.code and not _dried.values().has(material.shader):
				material.shader = _dry_shader(material.shader)

func _dry(material: Material) -> Material:
	if _indoor.has(material): return _indoor[material]
	var copy := material
	if material is BaseMaterial3D and not material.disable_fog:
		copy = material.duplicate()
		copy.disable_fog = true
	elif material is ShaderMaterial and not "fog_disabled" in material.shader.code:
		copy = material.duplicate()
		copy.shader = _dry_shader(material.shader)
	_indoor[material] = copy
	_indoor[copy] = copy
	return copy

static func _dry_shader(shader: Shader) -> Shader:
	_guard.lock()
	if not _dried.has(shader):
		var made := Shader.new()
		made.code = shader.code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode fog_disabled;")
		_dried[shader] = made
	var result: Shader = _dried[shader]
	_guard.unlock()
	return result

func _furnish(room: PoiRoom, data: Dictionary, plan: Dictionary) -> void:
	var furnished: Dictionary = _camp.ROOMS
	if not furnished.has(room.room_id): return
	var geometry := Rules.room_geometry(room)
	if data.has("steel"):
		var middle := Rect2(data.rect).get_center()
		var door := Rules.Doorway.new("steel", places.steel.translated(-Vector3(middle.x, StationLayout.LIFT, middle.y)), StationLayout.STEEL_DOOR)
		geometry.doorways.append(door)
		geometry.obstacles.append(door.pose * door.volume(0.0)) # Supplies stay out of the way too.
	var set_of: Dictionary = furnished[room.room_id].duplicate()
	# The real outline gives every room its own walls, so no row may insist on fitting.
	set_of.extras = set_of.rows + set_of.extras
	set_of.extra_count = set_of.extra_count + Vector2i.ONE * set_of.rows.size()
	set_of.rows = []
	# What the first repair needs has to have its place.
	var holds: Array = []
	if data.id == places.supplies.get("fuel"): holds.append([Furniture.GENERATOR])
	if data.id == places.supplies.get("kit"): holds.append([Furniture.SHELF])
	if not holds.is_empty(): set_of.rows = holds
	var key := "station-furniture-v1:%d:%s" % [plan.seed, data.id]
	if room is RoundRoom:
		var round_set: Dictionary = furnished[room.room_id].duplicate()
		round_set.rows = holds + round_set.rows
		room.furnish(round_set, key, geometry)
	else: Furniture.arrange(room, set_of, key, geometry)
	room.set_meta(&"geometry", geometry)
	if not data.torn: _keep_out_fog(room)

# --- Supplies ------------------------------------------------------------------

## Loose supplies lie on shelves, tables and the floor. They are spawned once per
## tile with the roadside loot, never again after a rebake.
func _stock(plan: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("station-stock:v1:%d" % plan.seed).hash()
	if not places.supplies.is_empty():
		var named := func(id: String) -> PoiRoom: return rooms.filter(func(room: PoiRoom) -> bool: return str(room.name) == id)[0]
		repair = OpeningSupplies.lay(plan.seed, _dispatch, named.call(places.supplies.kit), named.call(places.supplies.fuel))
	var eligible: Array[PoiRoom] = []
	var area := 0.0
	for index in rooms.size():
		var room := rooms[index]
		if not room.has_meta(&"geometry") or places.rooms[index].torn or str(room.room_id).begins_with("common_hall") or room.room_id == &"reception": continue
		eligible.append(room)
		area += room.footprint.x * room.footprint.y
		if room.function_id == "services" and goods.is_empty(): _lay(room, _content.fixed_item, rng, true)
	if eligible.is_empty(): return
	var budget := area / _content.area_per_supply * Difficulty.loot_scale() * (1.0 if plan.ruin.is_empty() else RUIN_SUPPLIES)
	var tables := _content.guaranteed_tables.duplicate()
	for slot in maxi(roundi(budget) - tables.size(), 0): tables.append(_content.loot_tables[slot % _content.loot_tables.size()])
	var start := rng.randi_range(0, eligible.size() - 1)
	for slot in tables.size(): _lay(eligible[(start + slot) % eligible.size()], tables[slot].roll(rng), rng, false)
	for room in eligible: room.remove_meta(&"geometry")

func _lay(room: PoiRoom, scene: PackedScene, rng: RandomNumberGenerator, on_floor: bool) -> void:
	var item := scene.instantiate() as Item
	var rest := Placement.resting_basis(item)
	var bounds := Transform3D(rest, Vector3.ZERO) * item.get_placement_bounds()
	var large := item.definition.is_large if item.definition != null else item.is_large
	item.free()
	var geometry: Rules.RoomGeometry = room.get_meta(&"geometry")
	var pose: Variant = null
	if not on_floor and not large and scene.resource_path not in ScavengeLoot.BULKY_SALVAGE:
		var slots := Rules.loot_slots(room)
		while pose == null and not slots.is_empty():
			var slot: Rules.LootSlot = slots.pop_at(rng.randi_range(0, slots.size() - 1))
			if slot.furniture.has_meta(StringName("taken_%d" % slot.index)) or not (slot.max_size - bounds.size).sign().min_axis_index() >= 0: continue
			if slot.max_size.x < bounds.size.x or slot.max_size.y < bounds.size.y or slot.max_size.z < bounds.size.z: continue
			slot.furniture.set_meta(StringName("taken_%d" % slot.index), true)
			pose = slot.pose * Transform3D(Basis.IDENTITY, Vector3(-bounds.get_center().x, 0.01 - bounds.position.y, -bounds.get_center().z))
	for attempt in 40:
		if pose != null: break
		var reach := room.footprint * 0.5 - Vector2.ONE * 1.1
		var at := Vector3(rng.randf_range(-reach.x, reach.x), 0.02 - bounds.position.y, rng.randf_range(-reach.y, reach.y))
		var box := AABB(bounds.position + at, bounds.size).grow(0.08)
		box.position.y += 0.1
		if geometry.obstacles.any(func(other: AABB) -> bool: return other.intersects(box)): continue
		pose = Transform3D(Basis.IDENTITY, at)
		geometry.obstacles.append(box)
	if pose != null: goods.append({"scene": scene.resource_path, "transform": room.transform * pose * Transform3D(rest, Vector3.ZERO)})

func loot(field: WorldField) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if is_opening_floor():
		var rv := DispatchNetwork.find(self).get_parent().get_node("NewRv/Chassis") as Chassis
		var cans := OpeningSupplies.cans(rv, RelayOpening.drive_length(field))
		var wanted := repair.size() - OpeningSupplies.POOL + cans
		if wanted > repair.size(): push_error("The first drive needs %d cans" % cans)
		for supply in repair.slice(0, wanted):
			result.append({"scene": supply.scene, "id": "%s:%s" % [instance_id, supply.id], "transform": global_transform * supply.transform})
	for index in goods.size():
		result.append({"scene": goods[index].scene, "id": "%s:floor-stock:%d" % [instance_id, index], "found": true, "transform": global_transform * goods[index].transform})
	return result

# --- In the world ----------------------------------------------------------------

## The floors the actor stands in, or null outdoors, on the roof and in the ruin.
static func enclosing(actor: Node3D) -> StationFloors:
	if actor == null or not actor.is_inside_tree(): return null
	for floors: StationFloors in actor.get_tree().get_nodes_in_group(&"station_floors"):
		if WorldEntities.same_world(floors, actor) and floors.contains(actor.global_position): return floors
	return null

## The station down the road from where a run starts. A staged scene without an opening has none.
func is_opening_floor() -> bool:
	if places.supplies.is_empty(): return false
	var network := DispatchNetwork.find(self)
	return network != null and network.get_parent().has_node("StartRun")

func contains(point: Vector3) -> bool:
	var local := to_local(point) + Vector3.UP * 0.4
	if not _bounds.has_point(local): return false
	for index in _boxes.size():
		if _shown[index].torn or not _boxes[index].has_point(local): continue
		var middle := _boxes[index].get_center()
		if _curves[index] == 0.0 or Vector2(local.x - middle.x, local.z - middle.z).length() < _curves[index]: return true
	return false

## The station whose storeys or roof hold this place. Its tile keeps what lies there,
## also where the building reaches over the seam.
static func holding(near: Node, point: Vector3) -> StationFloors:
	for floors: StationFloors in near.get_tree().get_nodes_in_group(&"station_floors"):
		if WorldEntities.same_world(floors, near) and floors._bounds.grow(1.0).has_point(floors.to_local(point)): return floors
	return null

func tile() -> ChunkGenerator:
	return get_parent().get_parent() as ChunkGenerator

func _ready() -> void:
	if moving_in: set_process(false)
	else: open()

## Call before the empty building joins the world. Rooms that come in hidden cost less.
func move_in() -> void:
	moving_in = true
	for entry in _shown: entry.node.visible = entry.always

func open(chunk: ChunkGenerator = null) -> void:
	moving_in = false
	set_process(true)
	add_to_group(&"station_floors")
	instance_id = get_parent().get_meta("poi_id", "")
	_show_near()
	var network := DispatchNetwork.find(self)
	if DispatchNetwork.station_of(instance_id).is_empty(): network = null
	# A tile can come before the network's first survey. An unknown station reads as
	# online, which would lock a battery into an abandoned one.
	if network != null and network.dispatch == null:
		network.changed.connect(_connect_station.bind(network), CONNECT_ONE_SHOT)
		return
	await _connect_station(network, chunk)

## Rooms whose circuits failed. No flashlight is needed for the first repair.
func dark_rooms() -> Array[String]:
	return MegashelterInteriorLighting.dark_room_ids(layout).filter(func(id: String) -> bool: return id not in places.supplies.values())

func _connect_station(network: DispatchNetwork, chunk: ChunkGenerator = null) -> void:
	var powered := network == null or network.online(instance_id)
	var dark := dark_rooms()
	for room in rooms:
		if chunk != null and chunk.slice_exhausted(): await chunk._pause()
		MegashelterInteriorLighting.apply(room, null, room != _dispatch and (not powered or str(room.name) in dark))
		_clear_lamps(room) # A failing tube keeps a copy of its glass.
		if str(room.name) not in places.supplies.values(): BunkerLighting.add_faults(room, layout.seed, str(room.name))
	for storey in _stairs:
		if chunk != null and chunk.slice_exhausted(): await chunk._pause()
		MegashelterInteriorLighting.apply(storey, null, not powered)
		_clear_lamps(storey)
	_lit_stairs = powered
	if chunk != null: await chunk._pause()
	station = RelayStation.new()
	station.name = "RelayStation"
	add_child(station)
	var desk := DispatchRoom.furnish(_dispatch, DispatchRoom.mirrored(layout.seed))
	station.setup(self, desk, network)
	await _clear_fog(_dispatch, chunk)
	station.wire()
	for index in rooms.size():
		if station.ducts.has(rooms[index]) and not places.rooms[index].torn: _keep_out_fog(station.ducts[rooms[index]])

## The lamps change their glass as the power comes and goes.
func _clear_lamps(room: PoiRoom) -> void:
	for tube: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
		if tube.material_override != null: tube.material_override = _dry(tube.material_override)
		if tube.has_meta(&"powered_material"): tube.set_meta(&"powered_material", _dry(tube.get_meta(&"powered_material")))

func _process(delta: float) -> void:
	_clock -= delta
	if _clock > 0.0: return
	_clock = 0.15
	_show_near()

## No window shows the rooms from outside, so they are only drawn around the camera.
func _show_near() -> void:
	var camera := get_viewport().get_camera_3d()
	var at := to_local(camera.global_position) if camera != null else Vector3.INF
	var near := at.is_finite() and Vector2(at.x, at.z).distance_to(Vector2(clampf(at.x, _bounds.position.x, _bounds.end.x), clampf(at.z, _bounds.position.z, _bounds.end.z))) < NEAR
	var reach := LEVELS_SEEN * StationLayout.RISE
	var inside := at.is_finite() and contains(camera.global_position)
	# The galleries of an empty silo look up and down on the doors of every storey around it.
	# These rooms join one at a time: the first drawing of many at once halts the game.
	var deep := inside and _deep.has_volume() and _deep.grow(DEEP_SEEN).has_point(at)
	var added := false
	for entry in _shown:
		var shown: bool = entry.always or (near and at.y > entry.low - reach and at.y < entry.high + reach)
		if not shown and deep and entry.low >= _deep.position.y - 1.0 and entry.low < _deep.end.y:
			shown = entry.node.visible or not added
			added = added or not entry.node.visible
		entry.node.visible = shown
	_look_from(inside)
	if near: _dry_guests()
	for mouth in _mouths: # An open door shows what lies behind it from far off.
		if not mouth.door.open or near: continue
		for entry in _shown:
			if absf(entry.low - mouth.level) < 1.0: entry.node.visible = true

## Seen from within, the ways out are as clear of the weather as the rooms, and eyes reach
## no further in the dark than in the bunkers.
func _look_from(inside: bool) -> void:
	if inside == _inside: return
	_inside = inside
	for way in get_children():
		if way is Room: way.face_weather(not inside)
	if not is_instance_valid(_eyes): _eyes = NightVisionEffect.find_for(self)
	if is_instance_valid(_eyes): _eyes.profile = INDOOR_EYES if inside else NightVisionEffect.DEFAULT_PROFILE

## Whatever comes in would glow in the dark from afar, grey with the distance fog of the
## world outside. It loses the fog while it is in a whole room and gets it back on leaving.
func _dry_guests() -> void:
	for guest in _guests.keys():
		if not is_instance_valid(guest): _guests.erase(guest)
		elif not contains(guest.global_position): _give_back(guest)
	var left := NEWCOMERS
	for group: StringName in [Groups.ITEMS, Groups.PURSUERS, Groups.CORPSES]:
		for node in get_tree().get_nodes_in_group(group):
			var guest := node as Node3D
			if guest == null or _guests.has(guest) or not WorldEntities.same_world(self, guest) or not contains(guest.global_position): continue
			if guest is Item and guest.is_being_placed: continue
			_guests[guest] = _take_fog(guest)
			left -= 1
			if left == 0: return

func _take_fog(guest: Node3D) -> Array[Dictionary]:
	var worn: Array[Dictionary] = []
	for visual: MeshInstance3D in guest.find_children("*", "MeshInstance3D", true, false):
		if visual.mesh == null: continue
		var whole := visual.material_override != null
		for surface in 1 if whole else visual.mesh.get_surface_count():
			var own := visual.material_override if whole else visual.get_surface_override_material(surface)
			var material := own if own != null else visual.mesh.surface_get_material(surface)
			if material == null: continue
			# A script holds on to a material it made, so that one changes where it is.
			if own != null and own.resource_path.is_empty():
				if own is BaseMaterial3D and not own.disable_fog:
					own.disable_fog = true
					worn.append({"made": own})
				elif own is ShaderMaterial and not "fog_disabled" in own.shader.code:
					worn.append({"made": own, "shader": own.shader})
					own.shader = _dry_shader(own.shader)
				continue
			var dry := _dry(material)
			if dry == material: continue
			worn.append({"visual": visual, "surface": -1 if whole else surface, "was": own, "dry": dry})
			if whole: visual.material_override = dry
			else: visual.set_surface_override_material(surface, dry)
	return worn

func _give_back(guest: Node3D) -> void:
	for entry in _guests[guest]:
		if entry.has("shader"): entry.made.shader = entry.shader
		elif entry.has("made"): entry.made.disable_fog = false
		elif not is_instance_valid(entry.visual): continue
		elif entry.surface < 0:
			if entry.visual.material_override == entry.dry: entry.visual.material_override = entry.was
		elif entry.visual.get_surface_override_material(entry.surface) == entry.dry: entry.visual.set_surface_override_material(entry.surface, entry.was)
	_guests.erase(guest)

func _exit_tree() -> void:
	if _inside: _look_from(false)
	for guest in _guests.keys():
		if is_instance_valid(guest): _give_back(guest)

func _physics_process(_delta: float) -> void:
	if station == null: return
	if not _lit_stairs and station.powered():
		_lit_stairs = true
		for storey in _stairs: MegashelterInteriorLighting.restore(storey, int(layout.seed))
	var player := get_tree().get_first_node_in_group(Groups.PLAYER) as Node3D
	var present: bool = player != null and WorldEntities.same_world(self, player) and player.get("is_player_dead") != true and contains(player.global_position)
	if present and not _present and station.network != null:
		station.network.arrive(instance_id)
		# A staged scene leaves the world's own encounters out on purpose.
		if station.network.get_parent().has_node("BlackApparitionEncounter"):
			_visits += 1
			_encounter = BlackApparitionEncounter.attach_interior(self, player, station.network.field(), layout.seed, _visits)
	if not present and is_instance_valid(_encounter):
		_encounter.queue_free()
		_encounter = null
	if not present and _present:
		station.leave_goods()
	_present = present
