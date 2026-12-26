extends Node
## The Overprint scenario of the bunker playground: one hunter in a generated
## bunker without other monsters, with its tuning on sliders.

const SCENE := preload("res://enemies/overprint/overprint.tscn")
const CARGO := preload("res://props/engine_upgraded.tscn")
const SCRAP := preload("res://props/scrap.tscn")
const Placement := preload("res://world/instances/interior_content_placement.gd")
const TUNING := {
	"Top speed (m/s)": [&"top_speed", 4.0, 14.0, 0.5],
	"Acceleration (m/s²)": [&"acceleration", 0.5, 8.0, 0.1],
	"Doorway hold (s)": [&"doorway_seconds", 0.5, 6.0, 0.1],
	"Hearing (x noise radius)": [&"hearing", 0.5, 5.0, 0.1],
	"Hearing asleep (x noise radius)": [&"sleeping_hearing", 0.5, 5.0, 0.1],
	"Hearing on the hunt (x noise radius)": [&"hunting_hearing", 0.5, 6.0, 0.1],
	"Notices you within (m)": [&"sense", 0.0, 10.0, 0.1],
	"Notices you within, asleep (m)": [&"sleeping_sense", 0.0, 10.0, 0.1],
	"Doorways run through on a guess": [&"guesses", 0, 5, 1],
	"Wandering speed (m/s)": [&"patrol_speed", 0.5, 6.0, 0.1],
	"Haul after a catch (s)": [&"seize_seconds", 0.3, 4.0, 0.1],
	"Listening pause (s)": [&"listen_seconds", 0.5, 8.0, 0.5],
}

var stage: Node3D
var actor: Overprint
## Off, the player stays where the fallback without a printer revives them.
var return_to_entrance := true
## Middles between head and tail. Below zero the layout seed picks.
var size := -1
var _died := false
var settings: OverprintSettings = preload("res://enemies/overprint/overprint_settings.tres").duplicate()

func setup(playground: Node3D, controls: PlaygroundControls) -> void:
	stage = playground
	controls.section("Overprint")
	controls.readout("State", _state)
	controls.readout("Distance", _distance)
	controls.readout("Size", func() -> String: return "%d of %d" % [actor.visual.middles, OverprintVisual.MAX_MIDDLES] if is_instance_valid(actor) else "")
	controls.readout("Player bodies in it", func() -> String: return str(actor.bodies_joined) if is_instance_valid(actor) else "")
	controls.buttons([
		["Asleep nearby", spawn_near],
		["Asleep on the deepest floor", spawn_in_bed],
		["Asleep by the jackpot", spawn_by_jackpot],
		["Play a broadcast near it", broadcast],
		["Visit it", visit],
		["Make a noise here", _noise],
		["Give scrap to throw", _give_scrap],
		["Leave remains here", leave_remains],
		["Grow by one body", func(): if is_instance_valid(actor): actor._grow()],
	])
	controls.slider("Size when placed (-1 = by seed)", -1, OverprintVisual.MAX_MIDDLES, 1, size, func(value: float): size = int(value))
	controls.section("Tuning")
	for label: String in TUNING:
		var row: Array = TUNING[label]
		controls.slider(label, row[1], row[2], row[3], settings.get(row[0]), func(value: float): settings.set(row[0], value))
	controls.note("Walking and running can be heard, crouching cannot, but close to any part of it you are noticed however quiet you are. Contact makes it lunge: get out of reach before its arms close, or it hauls you in. You come back in through the entrance, as after a print in the RV. It grows with every body it takes. Once woken it never sleeps again. Placing it again replaces the last one.")

## In the game a new body is printed in the RV, so the player always comes back in through the entrance.
func _physics_process(_delta: float) -> void:
	if stage == null or not is_instance_valid(stage.player) or not is_instance_valid(stage.inside): return
	var dead: bool = stage.player.is_player_dead
	if _died and not dead and return_to_entrance: stage.player.complete_world_transition(stage.inside.spawn_transform())
	_died = dead

func begin() -> void:
	_give_scrap()
	if "--jackpot" in OS.get_cmdline_user_args() and spawn_by_jackpot(): return
	if not spawn_near(): spawn_in_bed()

func _add(pose: Transform3D) -> void:
	if is_instance_valid(actor): actor.free()
	for resident in stage.inside.entities.get_children():
		if resident is Overprint: resident.free() # The bunker's own.
	actor = SCENE.instantiate()
	actor.settings = settings
	stage.inside.entities.add_child(actor)
	actor.global_transform = pose
	actor.reset_physics_interpolation()
	actor.configure(stage.inside, stage.player, size)

func spawn_in_bed() -> bool:
	stage.player.close_settings()
	var bed: Variant = Overprint.find_bed(stage.inside)
	if bed == null: return false
	_add(bed)
	return true

## As the bunker's own does it: a jackpot deep down, and the bed in the dark near it.
## The player starts a few rooms away with the flashlight in hand.
func spawn_by_jackpot() -> bool:
	stage.player.close_settings()
	var inside: PoiInterior = stage.inside
	for item in inside.entities.get_children():
		if item is Item and item.persistent_id == inside.content.cargo_id: item.free()
	var bed: Variant = Overprint.find_bed(inside)
	if bed == null: return false
	inside.hide_bed(bed)
	var placement := Placement.new(inside, RandomNumberGenerator.new())
	placement.reserve(bed, Overprint.BED)
	var rooms := InteriorContentGenerator.rooms_near(inside, InteriorContentGenerator.eligible_rooms(inside.layout, inside.profile), bed.origin)
	var cargo: Item = CARGO.instantiate()
	cargo.freeze = true
	for index: int in rooms:
		var spot: Variant = placement.item_pose(index, cargo, false)
		if spot == null: continue
		inside.entities.add_child(cargo)
		cargo.global_transform = spot
		inside.content.cargo_id = cargo.persistent_id
		inside.content.cargo_room = str(inside.layout.rooms[index].id)
		break
	if not cargo.is_inside_tree():
		cargo.free()
		return false
	inside.watch_cargo()
	_add(bed)
	var deepest := InteriorLayout.floor_count(inside.layout) - 1
	var map := inside.navigation.get_navigation_map()
	var best := INF
	var start := Vector3.INF
	for index in range(1, inside.rooms.size()):
		var anchor := inside.navigation_anchor(index)
		if inside.floor_at(inside.rooms[index].global_position) != deepest or anchor.distance_to(cargo.global_position) < 10.0 \
				or anchor.distance_to(actor.global_position) < 10.0: continue
		var route := NavigationServer3D.map_get_path(map, anchor, cargo.global_position, true)
		var length := 0.0
		for i in range(1, route.size()): length += route[i - 1].distance_to(route[i])
		if length < best:
			best = length
			start = anchor
	print("OVERPRINT_JACKPOT: %.1f m from the bed, start %.1f m away" % [cargo.global_position.distance_to(actor.global_position), best])
	if start.is_finite(): stage.player.complete_world_transition(Transform3D(Basis.IDENTITY, start + Vector3.UP * 0.08))
	return true

func broadcast() -> bool:
	stage.player.close_settings()
	if not is_instance_valid(actor): return false
	var speakers: Array = stage.inside.facility.sources.filter(func(source: BunkerFacilityProp) -> bool: return source.allows(BunkerFacilityProp.Event.PA_BROADCAST))
	speakers.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(actor.global_position) < b.global_position.distance_squared_to(actor.global_position))
	return not speakers.is_empty() and stage.inside.facility.trigger(BunkerFacilityProp.Event.PA_BROADCAST, speakers[0])

## In another room on this floor, a short walk away.
func spawn_near() -> bool:
	stage.player.close_settings()
	var inside: PoiInterior = stage.inside
	var from: Vector3 = stage.player.global_position
	var map := inside.navigation.get_navigation_map()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(inside.layout.seed)
	var placement := Placement.new(inside, rng)
	var rooms: Array[Dictionary] = []
	for index in inside.rooms.size():
		if inside.room_contains(index, from) or inside.floor_at(inside.rooms[index].global_position) != inside.floor_at(from): continue
		var route := NavigationServer3D.map_get_path(map, from, inside.navigation_anchor(index), true)
		var length := 0.0
		for i in range(1, route.size()): length += route[i - 1].distance_to(route[i])
		if length > 14.0: rooms.append({"index": index, "length": length})
	rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.length < b.length)
	for bounds: AABB in [Overprint.BED, Overprint.TIGHT_BED]:
		for room in rooms:
			var pose: Variant = placement.floor_pose(room.index, bounds, Vector3.ZERO, true)
			if pose == null: continue
			_add(pose)
			return true
	return false

func visit() -> bool:
	if not is_instance_valid(actor): return false
	var player: CharacterBody3D = stage.player
	player.close_settings()
	var map: RID = stage.inside.navigation.get_navigation_map()
	var ahead := -actor.global_basis.z
	for turn: float in [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0, PI]:
		var wish := actor.global_position + ahead.rotated(Vector3.UP, turn) * 5.0
		var spot := NavigationServer3D.map_get_closest_point(map, wish)
		if spot.distance_to(actor.global_position) < 3.8: continue
		var ray := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 1.5, actor.global_position + Vector3.UP * 1.5, 1, [player.get_rid()])
		if not player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): continue
		player.complete_world_transition(Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.08))
		player.look_at(Vector3(actor.global_position.x, player.global_position.y, actor.global_position.z))
		return true
	return false

func _noise() -> void:
	stage.player.close_settings()
	stage.inside.noise.emit_noise(stage.player.global_position, stage.inside.noise.rules.gunshot_loudness)

func leave_remains() -> CorpseProp:
	stage.player.close_settings()
	var remains := preload("res://props/corpse.tscn").instantiate() as CorpseProp
	remains.kind = "player"
	remains.item_name = "Player remains"
	stage.inside.entities.add_child(remains)
	remains.global_position = stage.player.global_position - stage.player.global_basis.z * 1.2 + Vector3.UP
	return remains

func _give_scrap() -> void:
	stage.player.close_settings()
	for _i in 3:
		var scrap := SCRAP.instantiate() as Item
		stage.inside.entities.add_child(scrap)
		scrap.global_position = stage.player.global_position + Vector3.UP
		scrap.pickup(stage.player)

func _state() -> String:
	if not is_instance_valid(actor): return "None in this bunker"
	var name_now := str(Overprint.Phase.find_key(actor.phase)).capitalize()
	return "%s%s%s, %.1f m/s" % [name_now, ", in a doorway" if actor.squeezing() else "", ", sparing you" if actor._fed else "", actor.speed]

func _distance() -> String:
	if not is_instance_valid(actor): return ""
	var inside: PoiInterior = stage.inside
	var floors: int = inside.floor_at(actor.global_position) - inside.floor_at(stage.player.global_position)
	return "%.0f m%s" % [actor.global_position.distance_to(stage.player.global_position), "" if floors == 0 else ", %d floor away" % absi(floors)]
