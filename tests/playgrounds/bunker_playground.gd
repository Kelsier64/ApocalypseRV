extends Node3D
const Event := BunkerFacilityProp.Event
const FACILITY_BUTTONS := {
	"Start fan": Event.FAN_START,
	"Stop fan": Event.FAN_STOP,
	"PA static": Event.PA_STATIC,
	"PA broadcast": Event.PA_BROADCAST,
	"Pipe knock": Event.PIPE_KNOCK,
	"Falling clamp": Event.FALL,
	"Drip": Event.DRIP,
}
const FULL_BUNKER := "Full bunker"
const FURNITURE_ROOMS := {
	"Hall 01 Â· Command": "hall_01",
	"Hall 02 Â· Mechanical and filtration": "hall_02",
	"Hall 03 Â· Evacuation living area": "hall_03",
	"Large 01 Â· Storage": "large_01",
	"Large 02 Â· Repair workshop": "large_02",
}
const SEED_META := &"bunker_playground_seed"

var inside: PoiInterior
var player: CharacterBody3D
var status: Label
var running := false
var preview: Camera3D
var inspection_light: DirectionalLight3D
var cutaway := false
var art_inspect := false
var inspect_index := 0
var inspect_corner := 0
func _ready() -> void:
	DisplayServer.window_set_title("ApocalypseRV - Bunker Test")
	var canvas := CanvasLayer.new()
	canvas.layer = 25
	add_child(canvas)
	status = Label.new()
	status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	status.position = Vector2(24,-130)
	status.add_theme_font_size_override("font_size",16)
	canvas.add_child(status)
	inside = PoiInterior.new()
	var seed_value := 42
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rooms="): inside.room_count = int(arg.trim_prefix("--rooms="))
		if arg.begins_with("--floors="): inside.target_floors = int(arg.trim_prefix("--floors="))
		if arg.begins_with("--seed="): seed_value = int(arg.trim_prefix("--seed="))
	if Engine.has_meta(SEED_META): seed_value = int(Engine.get_meta(SEED_META))
	var scenario := PlaygroundControls.scenario(FULL_BUNKER)
	var room_type: String = FURNITURE_ROOMS.get(scenario, "")
	var fixture := _furniture_fixture(seed_value, room_type) if not room_type.is_empty() else {}
	add_child(inside)
	if not await inside.build(seed_value, fixture):
		status.text = "FAIL: bunker build"
		return
	player = preload("res://player/player.tscn").instantiate()
	inside.add_child(player)
	player.transform = inside.spawn_transform()
	get_node("/root/Sfx").set_listener_viewport(get_viewport(), inside.profile.reverb)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(PackedStringArray([FULL_BUNKER] + FURNITURE_ROOMS.keys()), scenario)
	controls.readout("Layout seed", func() -> String: return str(seed_value))
	controls.buttons([
		["Previous seed", _restart_with_seed.bind(controls, seed_value - 1)],
		["Next seed", _restart_with_seed.bind(controls, seed_value + 1)],
	])
	if room_type.is_empty():
		controls.section("Generated content")
		controls.buttons([
			["Loot stash", _preview_stash],
			["Black Apparition", _preview_encounter.bind(BlackApparition.SCENE_PATH)],
			["Barrel Man", _preview_encounter.bind(RoadSpawns.BARREL_MAN_SCENE)],
			["Raker", _preview_encounter.bind("res://enemies/raker.tscn")],
		])
		controls.note("Buttons visit existing placements. Change the layout seed to find other encounters.")
		controls.section("Facility events")
		controls.note("Each button takes you to its source and plays the cue. Use a flashlight in dark rooms.")
		var buttons: Array = []
		for label: String in FACILITY_BUTTONS:
			buttons.append([label, _preview_facility.bind(FACILITY_BUTTONS[label])])
		controls.buttons(buttons)
	else:
		controls.note("Room preview starts with a flashlight and skips loot and monsters.")
	art_inspect = "--art-inspect" in OS.get_cmdline_user_args()
	preview = Camera3D.new()
	add_child(preview)
	var bounds: AABB = inside.rooms[0].occupancy()
	for room in inside.rooms: bounds = bounds.merge(room.transform * room.occupancy())
	var extent := maxf(bounds.size.x,bounds.size.z)
	preview.projection = Camera3D.PROJECTION_ORTHOGONAL
	preview.size = extent * 1.3
	preview.position = bounds.get_center() + Vector3(0.65,1,0.8)*extent
	preview.look_at(bounds.get_center())
	inspection_light = DirectionalLight3D.new()
	inspection_light.rotation_degrees = Vector3(-65,-30,0)
	inspection_light.light_energy = 1.2
	inspection_light.hide()
	add_child(inspection_light)
	status.text = "BUNKER / seed %d / %d rooms / %d floors\nF1 walk / F2 overview / F3 cutaway / F5 replay / F8 capture / R reset" % [seed_value,inside.rooms.size(),InteriorLayout.floor_count(inside.layout)]
	if not room_type.is_empty():
		var start := inside.navigation_anchor(1) + Vector3.UP * 0.1
		player.complete_world_transition(Transform3D(inside.rooms[1].global_basis, start))
		_equip_flashlight()
		player._toggle_flashlight()
		inspect_index = 1
		_inspect_view()
		status.hide()
	elif art_inspect:
		# Isolated inspection fixture; production only supplies the loose world prop.
		for actor in inside.entities.get_children():
			if actor is Monster or actor is BlackApparition: actor.process_mode = Node.PROCESS_MODE_DISABLED
		_equip_flashlight()
		var first_room := 0
		for arg in OS.get_cmdline_user_args():
			if not arg.begins_with("--inspect-room="): continue
			var wanted := arg.trim_prefix("--inspect-room=")
			for i in inside.rooms.size():
				if inside.layout.rooms[i].id == wanted or inside.rooms[i].room_id == wanted:
					first_room = i
					break
		_inspect_room(first_room)
	else:
		_equip_flashlight()
		inside.bind_player(player)
	print("BUNKER_PLAYGROUND: %s seed=%d" % [scenario, seed_value])
	if "--replay" in OS.get_cmdline_user_args(): _replay.call_deferred()

func _furniture_fixture(seed_value: int, room_type: String) -> Dictionary:
	var profile := PoiInterior.PROFILE.duplicate() as InteriorProfile
	profile.rooms = [PoiInterior.PROFILE.room("entry"), PoiInterior.PROFILE.room(room_type)]
	var manifest := InteriorLayout.generate(seed_value, 2, profile, 1)
	return {"layout": manifest, "explored": [], "actors": [], "content": inside.content}

func _restart_with_seed(controls: PlaygroundControls, seed_value: int) -> void:
	if running: return
	Engine.set_meta(SEED_META, seed_value)
	controls.restart()

func _equip_flashlight() -> void:
	var torch := preload("res://props/flashlight.tscn").instantiate() as Item
	inside.entities.add_child(torch)
	torch.interact(player)

func _preview_facility(event: BunkerFacilityProp.Event) -> bool:
	if running: return false
	var source: BunkerFacilityProp
	var source_room: PoiRoom
	var best := INF
	for candidate in inside.facility.sources:
		if event in [Event.FAN_START, Event.FAN_STOP]:
			if candidate.kind != BunkerFacilityProp.Kind.FAN: continue
			if not candidate.allows(Event.FAN_STOP if candidate.fan_running else Event.FAN_START): continue
		elif not candidate.allows(event): continue
		var room := candidate.get_parent().get_parent() as PoiRoom
		var score := candidate.global_position.distance_to(player.global_position)
		if room.get_meta(&"bunker_dark", false): score += 1000.0
		if score >= best: continue
		best = score
		source = candidate
		source_room = room
	if source == null:
		status.text = "Facility source unavailable. Try again or load a larger bunker."
		return false
	if event in [Event.FAN_START, Event.FAN_STOP]:
		source.prepare_fan(event == Event.FAN_STOP)
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	var aim := source.to_global(Vector3(0, 0.12, 0.16))
	var view_distance := 2.25
	if event in [Event.DRIP, Event.FALL]:
		aim.y = source_room.global_position.y + 1.01
		view_distance = 2.9
	var spot := inside.navigation_anchor(inside.rooms.find(source_room))
	var nav := inside.navigation.get_navigation_map()
	var space := get_world_3d().direct_space_state
	for lateral in [0.0, -0.9, 0.9, -1.8, 1.8]:
		var preferred := source.to_global(Vector3(lateral, 0, view_distance))
		preferred.y = source_room.global_position.y
		var nearest := NavigationServer3D.map_get_closest_point(nav, preferred)
		if nearest.distance_to(preferred) > 0.8: continue
		var ray := PhysicsRayQueryParameters3D.create(
			Vector3(nearest.x, preferred.y + 1.65, nearest.z), aim, 1)
		if not space.intersect_ray(ray).is_empty(): continue
		spot = nearest
		spot.y = preferred.y
		break
	player.complete_world_transition(Transform3D(source_room.global_basis, spot + Vector3.UP * 0.08))
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
	player.camera.look_at(aim)
	if source_room.get_meta(&"bunker_dark", false):
		if player.inventory.items.is_empty():
			_equip_flashlight()
		if not player._active_flashlight_state().get("on", false): player._toggle_flashlight()
	var fired := inside.facility.trigger(event, source)
	if fired:
		print("BUNKER_FACILITY_PREVIEW: ", FACILITY_BUTTONS.find_key(event), " ", source_room.name)
	return fired

func _preview_stash() -> bool:
	var counts := {}
	var best := 0
	var target: Item
	for actor in inside.entities.get_children():
		if not actor is Item or not actor.has_meta(&"initial_content_room"): continue
		var room: String = actor.get_meta(&"initial_content_room")
		counts[room] = counts.get(room, 0) + 1
		if counts[room] <= best: continue
		best = counts[room]
		target = actor
	if best < 3:
		status.text = "No loot stash on this seed. Try the next layout."
		return false
	return _visit_content(target)


func _preview_encounter(scene: String) -> bool:
	for actor in inside.entities.get_children():
		if actor.scene_file_path == scene and not actor.is_queued_for_deletion(): return _visit_content(actor)
	status.text = "This encounter is absent. Try the next layout."
	return false


func _visit_content(actor: Node3D) -> bool:
	if running: return false
	for i in inside.rooms.size():
		var room := inside.rooms[i]
		if not room.occupancy().grow(0.01).has_point(room.to_local(actor.global_position)): continue
		var landing := inside.navigation_anchor(i)
		var target := actor.global_position
		if target.slide(Vector3.UP).distance_to(landing.slide(Vector3.UP)) < 0.5:
			landing = NavigationServer3D.map_get_closest_point(inside.navigation.get_navigation_map(), landing + room.global_basis.z * 2.0)
		player.close_settings()
		player.camera.current = true
		player.set_physics_process(true)
		inspection_light.hide()
		player.complete_world_transition(Transform3D(room.global_basis, landing + Vector3.UP * 0.08))
		player.look_at(Vector3(target.x, player.global_position.y, target.z))
		player.camera.look_at(target + Vector3.UP * (0.0 if actor is Item else 0.6))
		print("BUNKER_CONTENT_PREVIEW: ", actor.scene_file_path, " ", room.name)
		return true
	return false


func _inspect_room(index: int) -> void:
	inspect_index = posmod(index, inside.rooms.size())
	var room := inside.rooms[inspect_index]
	player.complete_world_transition(Transform3D(room.global_basis, inside.navigation_anchor(inspect_index) + Vector3.UP * 0.1))
	player.camera.current = true
	inspection_light.hide()
	player.set_physics_process(true)
	_inspect_view()
	status.text = "ART INSPECT / %s / %s / %s\nF4 turn / F6 next / F7 previous / RMB flashlight / F8 capture" % [room.name, room.room_id, "DARK" if room.get_meta("bunker_dark", false) else "LIT"]
	print("BUNKER_ART_VIEW: %s %s dark=%s" % [room.name, room.room_id, room.get_meta("bunker_dark", false)])
func _inspect_view() -> void:
	var room := inside.rooms[inspect_index]
	var corners := [Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]
	var corner: Vector2 = corners[inspect_corner]
	var target := room.to_global(Vector3(room.footprint.x * 0.33 * corner.x, 1.2, room.footprint.y * 0.33 * corner.y))
	player.look_at(Vector3(target.x, player.global_position.y, target.z))
	player.camera.look_at(target)
func _replay() -> void:
	if running: return
	running = true
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	var paused_enemies: Array[Node3D] = []
	for actor in inside.entities.get_children():
		if actor is Monster or actor is BlackApparition:
			actor.process_mode = Node.PROCESS_MODE_DISABLED
			paused_enemies.append(actor)
	var replay = preload("res://tests/playgrounds/bunker_replay.gd").new()
	var passed: bool = await replay.run(inside,player,func(text): status.text = text)
	for actor in paused_enemies:
		if is_instance_valid(actor): actor.process_mode = Node.PROCESS_MODE_INHERIT
	status.text = "PASS / bunker traversal" if passed else "FAIL / inspect log"
	running = false
	if "--quit-after-replay" in OS.get_cmdline_user_args(): get_tree().quit(0 if passed else 1)
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or player == null: return
	if event.keycode == KEY_F1:
		player.camera.current = true
		player.set_physics_process(true)
		inspection_light.hide()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event.keycode == KEY_F2 and not running:
		preview.current = true
		player.set_physics_process(false)
		inspection_light.show()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if event.keycode == KEY_F3:
		cutaway = not cutaway
		for room in inside.rooms:
			for mesh in room.get_node("Visuals").get_children():
				if str(mesh.name).begins_with("Ceiling"): mesh.visible = not cutaway
	if event.keycode == KEY_F5: _replay()
	if art_inspect and not running and event.keycode == KEY_F4:
		inspect_corner = (inspect_corner + 1) % 4
		_inspect_view()
	if art_inspect and not running and event.keycode == KEY_F6: _inspect_room(inspect_index + 1)
	if art_inspect and not running and event.keycode == KEY_F7: _inspect_room(inspect_index - 1)
	if event.keycode == KEY_R and not running: get_tree().reload_current_scene()
	if event.keycode == KEY_F8:
		get_viewport().get_texture().get_image().save_png("res://.godot/bunker-view.png")
		if art_inspect:
			var room := inside.rooms[inspect_index]
			var beam_on: bool = player.inventory.active_item().get("state", {}).get("flashlight", {}).get("on", false)
			var filename := "res://.godot/bunker-art-%s-%s.png" % [room.room_id, "on" if beam_on else "off"]
			get_viewport().get_texture().get_image().save_png(filename)
			print("BUNKER_CAPTURE: " + filename)
		print("BUNKER_CAPTURE: .godot/bunker-view.png")
func _exit_tree() -> void:
	Input.action_release("move_forward")
	Input.action_release("interact")
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null: sfx.set_listener_viewport(get_tree().root)
