extends Node3D
## The occupied entrance block of a relay lives in the streamed world.
## Only the maintenance door leads to a different World3D.
const Landing := preload("res://world/megashelter/relay_landing.gd")
const Room := preload("res://world/megashelter/megashelter_room.gd")
const Cut := preload("res://world/megashelter/relay_shell_cut.gd")
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Camp := preload("res://world/instances/megashelter_room_furniture.gd")
const RATIONS := preload("res://world/loot_tables/rations.tres")
const STOCK := preload("res://world/loot_tables/megashelter.tres")
const DISPATCH := preload("res://world/poi_kit/rooms/megashelter/dispatch.tscn")
const USES := {
	"sleeping": [Furniture.BED, Camp.CAMP_COT, Furniture.LOCKER],
	"medical": [Camp.WARD_BED, Furniture.COT, Furniture.SHELF],
	"storage": [Furniture.SHELF, Furniture.CRATE_STACK, Furniture.CRATE],
	"services": [Furniture.WORKBENCH, Furniture.SWITCHGEAR, Furniture.LOCKER],
	"canteen": [Furniture.TABLE, Furniture.TABLE, Furniture.RATIONS],
}
const SERVICE := Vector3(-6.23, 0, 0)
var instance_id := ""
var station: RelayStation
var rooms: Array[PoiRoom] = []
var layout: Dictionary
var profile: InteriorProfile
var entities: Node3D
var levels: int
var goods: Array[Dictionary] = []
var _dispatch: PoiRoom
var _present := false
var _visits := 0
var _encounter: BlackApparitionEncounter
var _map: FloorMap


func assemble(plan: Dictionary) -> void:
	name = "Floors"
	position = Cut.origin(plan) + Vector3.UP * 0.06
	var rng := RandomNumberGenerator.new()
	rng.seed = ("relay-floors:%d" % plan.seed).hash()
	var damaged: bool = not plan.ruin.is_empty()
	levels = 4 if damaged else rng.randi_range(3, 4)
	layout = {"seed": plan.seed, "rooms": []}
	var functions := USES.keys()
	for level in levels:
		var y := level * Landing.RISE
		var landing := Landing.new()
		landing.assemble(level, level == levels - 1, damaged and level == levels - 1)
		_add(landing, Vector3(0, y, 0))
		var room: PoiRoom
		if level == 0:
			_dispatch = DISPATCH.instantiate()
			room = _dispatch
		else:
			var purpose: String = functions.pop_at(rng.randi_range(0, functions.size() - 1))
			room = Room.new()
			room.room_id = StringName(purpose)
			room.function_id = purpose
			room.footprint = Vector2(7, 6)
			room.single_entry = true
			room._build()
			_furnish(room, rng)
		_add(room, Vector3(-2.9, y, -4.4))
	_stock(rng)


func _add(room: PoiRoom, at: Vector3) -> void:
	room.position = at
	room.name = "Level%d_%s" % [rooms.size()/2, room.room_id]
	add_child(room)
	rooms.append(room)
	layout.rooms.append({"id": str(room.name), "definition": str(room.room_id), "content_version": 1})


func _furnish(room: PoiRoom, rng: RandomNumberGenerator) -> void:
	var pool: Array = USES[str(room.room_id)]
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	if room.room_id == &"canteen": side = -1.0
	for i in 3:
		if i == 1 and room.room_id == &"canteen": continue
		var model: Node3D = pool[i].instantiate()
		var x := side if i == 0 else -side
		model.position = Vector3(x * 2.05, 0, -0.4)
		model.rotation.y = -x * PI/2
		if i == 2:
			model.position = Vector3(0, 0, -2.1)
			model.rotation.y = 0
		room.get_node("Furnishings").add_child(model)


## Spawn through the same once-per-tile path as roadside loot, never on a rebake.
func _stock(rng: RandomNumberGenerator) -> void:
	_supply(RATIONS.roll(rng), Vector3(0.2, 0.35, 0.95))
	_supply(STOCK.roll(rng), Vector3(5.45, 0.35, -0.68))
	for level in range(1, levels):
		var at := rooms[level*2 + 1].position
		_supply((STOCK if level % 2 else RATIONS).roll(rng), at + Vector3(0, 0.32, -0.65))
		if rooms[level*2 + 1].room_id == &"services":
			_supply(load(ScavengeLoot.CIRCUIT_BOARD_RACK), at + Vector3(0, 0.4, 1.4))


func _supply(scene: PackedScene, at: Vector3) -> void:
	goods.append({"scene": scene.resource_path, "transform": Transform3D(Basis.IDENTITY, at)})


func loot() -> Array[Dictionary]:
	var placements: Array[Dictionary] = []
	for i in goods.size():
		placements.append({"scene": goods[i].scene, "id": "%s:floor-stock:%d" % [instance_id, i],
			"transform": global_transform * goods[i].transform})
	return placements


func contains(point: Vector3) -> bool:
	var local := to_local(point)
	return local.y < levels * Landing.RISE and Cut.INNER.has_point(local + Vector3.UP * 0.4)


func _ready() -> void:
	add_to_group(&"relay_floors")
	instance_id = get_parent().get_meta("poi_id", "")
	var network := DispatchNetwork.find(self)
	if DispatchNetwork.station_of(instance_id).is_empty(): network = null
	# A streamed tile can precede the network's first survey. Unknown stations
	# read as online, which would lock a battery into an abandoned station.
	if network != null and network.dispatch == null:
		network.changed.connect(_connect_station.bind(network), CONNECT_ONE_SHOT)
		return
	_connect_station(network)


func _connect_station(network: DispatchNetwork) -> void:
	profile = InteriorProfiles.get_profile(&"megashelter")
	var dark := MegashelterInteriorLighting.dark_room_ids(layout, profile)
	for room in rooms:
		var unpowered := network != null and not network.online(instance_id)
		MegashelterInteriorLighting.apply(room, profile.room(room.room_id), room != _dispatch and (unpowered or str(room.name) in dark))
		BunkerLighting.add_faults(room, layout.seed, str(room.name))
	station = RelayStation.new()
	station.name = "RelayStation"
	add_child(station)
	station.setup(self, DispatchRoom.furnish(_dispatch, DispatchRoom.mirrored(layout.seed)), network)
	station.wire()


func _physics_process(_delta: float) -> void:
	if station == null: return
	var player := get_tree().get_first_node_in_group(Groups.PLAYER) as Node3D
	var present: bool = player != null and WorldEntities.same_world(self, player) and contains(player.global_position) and player.get("is_player_dead") != true
	if present and not _present and station.network != null:
		station.network.arrive(instance_id)
		# The staged demo deliberately removes the world's encounter scheduler.
		if station.network.get_parent().has_node("BlackApparitionEncounter"):
			_visits += 1
			_encounter = BlackApparitionEncounter.attach_interior(self, player, station.network.field(), layout.seed, _visits)
	if not present and is_instance_valid(_encounter):
		_encounter.queue_free()
		_encounter = null
	if present:
		if _map == null: _add_map()
		_map.visit(to_local(player.global_position))
	elif _map != null:
		_map.hide()
	if not present and _present:
		entities = WorldEntities.get_container(self)
		station.leave_goods()
	_present = present


func _add_map() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	HUDVisibility.attach(layer)
	_map = FloorMap.new()
	_map.interior = self
	_map.position = Vector2(24, 180)
	_map.size = Vector2(600, 440)
	_map.hide()
	layer.add_child(_map)


func _input(event: InputEvent) -> void:
	if not _present or not event is InputEventKey or not event.pressed or event.echo: return
	var player := get_tree().get_first_node_in_group(Groups.PLAYER)
	if player == null or player.is_gameplay_input_blocked(): return
	if event.keycode == KEY_M:
		_map.visible = not _map.visible
		_map.floor_index = _map.current / 2
	elif _map.visible and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_map.floor_index = clampi(_map.floor_index + (1 if event.keycode == KEY_PAGEUP else -1), 0, levels - 1)
	else: return
	_map.queue_redraw()


class FloorMap extends "res://world/instances/interior_map.gd":
	var current := -1
	var seen: Array[int] = []

	func visit(at: Vector3) -> void:
		var level := clampi(roundi(at.y / Landing.RISE), 0, interior.levels - 1)
		var index := level * 2 + int(at.z < Landing.START and at.x < 0.8)
		if index == current: return
		current = index
		if index not in seen: seen.append(index)
		if visible: queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.04, 0.045, 0.94))
		var title := "GROUND FLOOR" if floor_index == 0 else "FLOOR %d" % (floor_index + 1)
		draw_string(ThemeDB.fallback_font, Vector2(16, 28), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
		var hall := floor_index * 2
		if hall in seen:
			var color := Color("a87c38") if current == hall else Color("24555a")
			draw_rect(Rect2(48, 290, 504, 110), color)
			var stairs := Rect2(340, 60, 212, 230)
			draw_rect(stairs, color)
			_draw_stairs(stairs)
		if hall + 1 in seen:
			draw_rect(Rect2(48, 60, 288, 226), Color("a87c38") if current == hall + 1 else Color("24555a"))
