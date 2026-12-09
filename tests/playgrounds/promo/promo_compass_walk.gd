extends RefCounted
## Film the production compass at walkable approaches to generated Megashelters.

const COMPASS := "res://props/electronic_compass.tscn"
const PLAYER := preload("res://tests/playgrounds/promo/promo_player.gd")
const STREAM_TIMEOUT_MS := 60000
const SIGNAL_TIMEOUT_MS := 10000

var locations: Array[Dictionary] = []
var current_location := 0

func configure(field: WorldField, entries: Array) -> bool:
	for entry: Dictionary in entries:
		var site := field.megashelter_site(int(entry.row))
		if site.is_empty(): return false
		var building: Transform3D = site.building
		var bounds: AABB = site.local_building_bounds
		var entrance: Vector3 = site.exterior_plan.access_point
		var point := building * Vector3(entrance.x, 0.0, bounds.end.z + float(entry.runup))
		var heading := (building.origin - point).slide(Vector3.UP)
		point.y = field.height_at(point.x, point.z)
		locations.append({
			"label": entry.label, "id": site.id, "s": site.s,
			"pose": Transform3D(Basis.looking_at(heading), point),
		})
	return not locations.is_empty()

func prepare(world) -> bool:
	var actor: PLAYER = world.actor
	actor.camera_locked = true
	# Entry uses the same collision and body clearance checks as a live jump.
	await world.get_tree().physics_frame
	if world._outdoor_entrance(locations[0].id) == null or not _land(world, locations[0].pose): return false
	var slot := actor.inventory.items.size()
	if not actor.add_item(ItemNames.ELECTRONIC_COMPASS, false, COMPASS): return false
	actor.camera_locked = false
	actor._set_active_slot(slot)
	actor.camera_locked = true
	return await _wait_for_signal(world, locations[0].id)

func teleport(world, index: int) -> void:
	var actor: PLAYER = world.actor
	var generator: Node = world.get_node("WorldGenerator")
	var location := locations[index]
	var pose: Transform3D = location.pose
	world.take_ready = false
	actor.camera_locked = true
	actor.set_physics_process(false)
	actor.velocity = Vector3.ZERO
	actor.global_transform = pose
	actor.reset_physics_interpolation()
	world._set_streaming_window(pose.origin)
	var deadline := Time.get_ticks_msec() + STREAM_TIMEOUT_MS
	while not (world._terrain_ready(generator) and world._outdoor_entrance(location.id) != null):
		if Time.get_ticks_msec() >= deadline:
			world._fail("Could not stream the approach to " + str(location.label))
			return
		await world.get_tree().process_frame
	await world.get_tree().physics_frame
	if not _land(world, pose) or not await world._settle_player():
		world._fail("Could not place the player at " + str(location.label))
		return
	if not await _wait_for_signal(world, location.id):
		world._fail("The compass could not find the building at " + str(location.label))
		return
	current_location = index
	actor.camera_locked = false
	world.take_ready = true
	world.director.notify(location.label)
	print("PROMO LOCATION: ", location.id, " position=", actor.global_position)

func can_teleport(world) -> bool:
	var actor: PLAYER = world.actor
	var instances := world.get_node("PoiInstances") as PoiInstanceManager
	return (
		world.take_ready
		and instances.state == PoiInstanceManager.State.OUTDOOR
		and actor.get_player_mode() == PLAYER.PlayerMode.NORMAL
		and actor.locomotion_state == PLAYER.LocomotionState.NORMAL
		and not actor.settings_open
	)

func _land(world, pose: Transform3D) -> bool:
	var actor: PLAYER = world.actor
	var space := actor.get_world_3d().direct_space_state
	var capsule := PhysicsShapeQueryParameters3D.new()
	capsule.shape = actor.standing_collision_shape
	capsule.collision_mask = actor.collision_mask
	capsule.exclude = [actor.get_rid()]
	for offset in [Vector3.ZERO, Vector3.LEFT * 2.0, Vector3.RIGHT * 2.0, Vector3.BACK * 2.0]:
		var point: Vector3 = pose * offset
		var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 4.0, point - Vector3.UP * 4.0, 1, capsule.exclude)
		var ground := space.intersect_ray(ray)
		if ground.is_empty() or ground.normal.y < cos(actor.floor_max_angle): continue
		var landing := Transform3D(pose.basis, ground.position + Vector3.UP * 0.10)
		capsule.transform = landing * actor.standing_collision_transform
		if not space.intersect_shape(capsule, 1).is_empty(): continue
		actor.global_transform = landing
		actor.camera.rotation = Vector3.ZERO
		actor.velocity = Vector3.ZERO
		actor.reset_physics_interpolation()
		actor.set_physics_process(true)
		return true
	return false

func _wait_for_signal(world, site_id: String) -> bool:
	var compass := world.actor.held_item_node as ElectronicCompass
	if compass == null or not compass.enabled or compass.condition <= 0.0: return true
	var deadline := Time.get_ticks_msec() + SIGNAL_TIMEOUT_MS
	while compass.target_site.get("id", "") != site_id:
		if Time.get_ticks_msec() >= deadline: return false
		await world.get_tree().process_frame
	return true
