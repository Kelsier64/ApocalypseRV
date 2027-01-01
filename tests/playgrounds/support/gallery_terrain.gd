extends RefCounted
## One camera setup per selected terrain reference.

const Capture := preload("gallery_capture.gd")
const FOREST := Vector2(15, -2019)
const BRIDGE := Vector2(-3562.519, -1224.025)


static func road_pose(field: WorldField, shot: String) -> Transform3D:
	var center := BRIDGE if shot == "driving-rain" else FOREST
	var nearest := INF
	var parked := Transform3D.IDENTITY
	for road: OpenRoad in field.locations.roads_in(Rect2(center - Vector2(400, 400), Vector2(800, 800))):
		var along := 50.0
		while along < road.along[-1] - 80.0:
			var pose := road.pose_at(along)
			var distance := Vector2(pose.origin.x, pose.origin.z).distance_to(center)
			if distance < nearest:
				nearest = distance
				parked = road.pose_at(along - 21.0) if shot == "driving-rain" else pose
			along += 5.0
	parked.origin.y = field.height_at(parked.origin.x, parked.origin.z)
	return parked


static func shoot(stage: Node3D, shot: String) -> void:
	var rv: Chassis = stage.rv
	var player: CharacterBody3D = stage.player
	var clock: WorldClock = stage.clock
	rv.headlights_requested = true
	rv.interior_requested.cabin = true
	var tree := stage.get_tree()
	var exterior := shot.begins_with("rv-exterior")
	var forest := shot == "forest-road"
	if exterior or forest:
		clock.set_time(1, 7.3 if exterior else 16.9)
		clock.apply_time()
		await tree.create_timer(0.45).timeout
		var eye := rv.to_global(Vector3(6, 0, -10) if exterior else Vector3(-3, 0, 16))
		eye.y = stage.field.height_at(eye.x, eye.z) + 0.15
		var target := rv.to_global(Vector3(0.3, 1.41, -2) if exterior else Vector3(4, 1.9, -1))
		await Capture.stand(player, eye, target, 60.0)
		if forest: await tree.create_timer(5.0).timeout # Give the streamed forest time to come out of the fog.
	else:
		clock.set_time(1, 10.0 if shot == "rv-interior" else 11.0)
		if shot == "driving-rain": clock.weather.set_weather(Vector3(0, 1, 0), true)
		clock.apply_time()
		await Capture.stand(player, rv.to_global(Vector3(0, 0.57, 3.2)), rv.to_global(Vector3(0, 1.45, -4.8)), 74.0)
		if shot != "rv-interior":
			rv.get_node("DriverSeat").interact_hold(player)
			await tree.create_timer(0.7).timeout
			rv.set_engine_running(true)
			rv.allow_test_controls = true
			rv.handbrake = false
			rv.set_gear(1)
			await tree.create_timer(0.25).timeout
			Input.action_press("move_forward")
			await tree.create_timer(6.1 if shot == "driving-rain" else 4.4).timeout
			await Capture.finish(stage.get_window())
			Input.action_release("move_forward")
			return
	await Capture.finish(stage.get_window())
