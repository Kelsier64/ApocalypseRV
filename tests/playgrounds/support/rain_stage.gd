extends Node
## Controls of the bunker playground's rain room scenario.

const RAKER := preload("res://enemies/raker.tscn")
const Placement := preload("res://world/instances/interior_content_placement.gd")
## Metres between a stand and the doorway it looks through.
const BACK := 2.2

var stage: Node3D
var raker: Raker


func setup(playground: Node3D, controls: PlaygroundControls) -> void:
	stage = playground
	controls.section("Rain room")
	controls.buttons([
		["Doorway outside", visit_door],
		["Inside", visit_room],
		["Sleeping Raker next door", spawn_raker.bind(true)],
		["Raker comes to you", spawn_raker.bind(false)],
	])
	controls.readout("Footsteps", _step_readout)
	controls.readout("Raker", _raker_readout)
	controls.note("Run inside the room and then outside it, and watch whether the Raker wakes. No other monsters or loot.")


func begin() -> void:
	visit_door()


func rain() -> BunkerDownpour:
	return stage.inside.noise.downpour


## The doorway of the rain room that leads to open floor, as a pose looking out.
func doorway() -> Transform3D:
	var room: PoiRoom = rain().flood.room
	return room.global_transform * PoiFurniturePlacementRules.room_geometry(room).doorways[0].pose


func visit_door() -> bool:
	if rain() == null: return false
	var door := doorway()
	var room: PoiRoom = rain().flood.room
	# Door poses face into the room.
	var out := (door.origin - room.global_position).slide(Vector3.UP).normalized()
	var axis := door.basis.z.normalized() * signf(door.basis.z.dot(out))
	return _stand(door.origin + axis * BACK, room.global_position + Vector3.UP * 1.3)


func visit_room() -> bool:
	if rain() == null: return false
	var door := doorway()
	return _stand(rain().flood.room.global_position, door.origin + Vector3.UP * 1.4)


## Asleep in the nearest other room of this floor, or awake there and on its way to the player.
func spawn_raker(asleep: bool) -> bool:
	if rain() == null: return false
	if is_instance_valid(raker): raker.free()
	raker = RAKER.instantiate() as Raker
	var inside: PoiInterior = stage.inside
	var middle := rain().flood.room.global_position
	var shape := raker.get_node("CollisionShape") as CollisionShape3D
	var bounds := shape.transform * shape.shape.get_debug_mesh().get_aabb()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(inside.layout.seed)
	var placement := Placement.new(inside, rng)
	var order := range(1, inside.rooms.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return inside.rooms[a].global_position.distance_squared_to(middle) < inside.rooms[b].global_position.distance_squared_to(middle))
	for index: int in order:
		if index == rain().flood.room_index or inside.floor_at(inside.rooms[index].global_position) != inside.floor_at(middle): continue
		var pose: Variant = placement.floor_pose(index, bounds, Vector3.ZERO, false)
		if pose == null: continue
		raker.position = inside.entities.to_local(pose.origin)
		raker.set_meta("bunker_actor_id", "playground:rain")
		BunkerContent.configure_monster(raker)
		inside.entities.add_child(raker)
		raker.configure_bunker_behavior(inside, index, -1, asleep)
		if not asleep: raker.bunker_behavior.summon(raker, stage.player.feet_position(), 20.0)
		stage.player.close_settings()
		return true
	raker.free()
	return false


func _stand(spot: Vector3, aim: Vector3) -> bool:
	var player: CharacterBody3D = stage.player
	var landing := NavigationServer3D.map_get_closest_point(stage.inside.navigation.get_navigation_map(), spot)
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	stage.inspection_light.hide()
	player.complete_world_transition(Transform3D(Basis.IDENTITY, landing + Vector3.UP * 0.08))
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
	player.camera.look_at(aim)
	return true


func _step_readout() -> String:
	if stage.player == null: return ""
	if rain() == null: return "This seed has no rain room"
	return "Covered by the water" if rain().covers(stage.player.global_position) else "Heard by monsters"


func _raker_readout() -> String:
	if not is_instance_valid(raker) or raker.is_dead: return "None"
	var away := raker.global_position.distance_to(stage.player.global_position)
	return "%s, %d m away" % ["Asleep" if raker.bunker_behavior.dormant else "Awake", roundi(away)]
