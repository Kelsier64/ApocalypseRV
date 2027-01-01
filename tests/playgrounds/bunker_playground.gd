extends Node3D

const Gallery := preload("support/gallery_capture.gd")
const Event := BunkerFacilityProp.Event
const FACILITY_BUTTONS := {
	"Start fan": Event.FAN_START,
	"Stop fan": Event.FAN_STOP,
	"PA static": Event.PA_STATIC,
	"PA broadcast": Event.PA_BROADCAST,
	"Pipe knock": Event.PIPE_KNOCK,
	"Falling clamp": Event.FALL,
}
const FULL_BUNKER := "Full bunker"
const HAZARD_SCENARIO := "Environmental hazards"
const HAZARD_SEED := 512
const HAZARD_VISITS := {
	"Visit steam pipe": BunkerHazard.Kind.STEAM,
	"Visit standing water": BunkerHazard.Kind.WATER,
	"Visit collapse": BunkerHazard.Kind.COLLAPSE,
	"Visit hanging wire": BunkerHazard.Kind.WIRE,
}
const FLOOD_SCENARIO := "Flooded rooms"
const FLOOD_SEED := 8
const ENCOUNTER_BEHAVIOR := "Encounter behavior"
const OVERPRINT := "Overprint"
const OVERPRINT_SEED := 8
const ALARM := "Indoor alarm"
const ALARM_SEED := 14
const RAIN := "Rain room"
const RAIN_SEED := 13
const Placement := preload("res://world/instances/interior_content_placement.gd")
const FURNITURE_ROOMS := {
	"Hall 01 · Command": "hall_01",
	"Hall 02 · Mechanical and filtration": "hall_02",
	"Hall 03 · Evacuation living area": "hall_03",
	"Large 01 · Storage": "large_01",
	"Large 02 · Repair workshop": "large_02",
	"Medium 01 · Dormitory": "medium_01",
	"Medium 02 · Infirmary": "medium_02",
	"Small 01 · Guard post": "small_01",
	"Small 02 · Supplies": "small_02",
	"Small 03 · Medical stores": "small_03",
}
const StairFixture := preload("res://tests/support/bunker_stair_fixture.gd")
const STAIR_ROOMS := {
	"Stairs · Switchback": "stairs_switchback",
	"Stairs · Well": "stairs_well",
	"Stairs · Straight": "stairs_straight",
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
var behavior_actor: CharacterBody3D
var flood_visit := -1
var leak_visit := {}
var overprint_stage: Node
var alarm_stage: Node
var rain_stage: Node
func _ready() -> void:
	if Gallery.active(): Gallery.prepare(get_window())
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
	if scenario == HAZARD_SCENARIO: seed_value = HAZARD_SEED
	if scenario == FLOOD_SCENARIO and not Engine.has_meta(SEED_META): seed_value = FLOOD_SEED
	if scenario == ALARM and not Engine.has_meta(SEED_META): seed_value = ALARM_SEED
	if scenario == RAIN and not Engine.has_meta(SEED_META): seed_value = RAIN_SEED
	if scenario == OVERPRINT:
		if not Engine.has_meta(SEED_META) and not "--seed=" in " ".join(OS.get_cmdline_user_args()): seed_value = OVERPRINT_SEED
		if inside.target_floors == 0: inside.target_floors = 2
	inside.populate_content = scenario not in [ENCOUNTER_BEHAVIOR, HAZARD_SCENARIO, FLOOD_SCENARIO, OVERPRINT, ALARM, RAIN]
	var room_type: String = FURNITURE_ROOMS.get(scenario, "")
	var fixture := _furniture_fixture(seed_value, room_type) if not room_type.is_empty() else {}
	if STAIR_ROOMS.has(scenario):
		room_type = STAIR_ROOMS[scenario]
		fixture = StairFixture.saved(seed_value, room_type)
	add_child(inside)
	if not await inside.build(seed_value, fixture):
		status.text = "FAIL: bunker build"
		return
	player = preload("res://player/player.tscn").instantiate()
	inside.add_child(player)
	player.transform = inside.spawn_transform()
	get_node("/root/Sfx").set_listener_viewport(get_viewport(), inside.profile.reverb)
	var controls := PlaygroundControls.new()
	controls.name = "PlaygroundControls"
	add_child(controls)
	controls.scenarios(PackedStringArray([FULL_BUNKER, ENCOUNTER_BEHAVIOR, OVERPRINT, ALARM, RAIN, HAZARD_SCENARIO, FLOOD_SCENARIO] + FURNITURE_ROOMS.keys() + STAIR_ROOMS.keys()), scenario)
	controls.readout("Layout seed", func() -> String: return str(seed_value))
	SanControls.add(controls, player)
	if scenario != HAZARD_SCENARIO:
		controls.buttons([
			["Previous seed", _restart_with_seed.bind(controls, seed_value - 1)],
			["Next seed", _restart_with_seed.bind(controls, seed_value + 1)],
		])
	if room_type.is_empty():
		controls.section("Floor power")
		for level in inside.generators.size():
			controls.button("Visit generator B%d" % (level + 1), _visit_generator.bind(level))
		controls.buttons([
			["Hold battery", _hold_supply.bind(preload("res://props/battery.tscn"))],
			["Hold gasoline can", _hold_supply.bind(preload("res://props/gas_can.tscn"))],
		])
		controls.section("Leaks")
		controls.buttons([
			["Next leak in a flooded room", _visit_leak.bind("flood")],
			["Next leak over a live pool", _visit_leak.bind("pool")],
			["Next leak on a dry floor", _visit_leak.bind("dry")],
		])
	if scenario == HAZARD_SCENARIO:
		controls.section("Environmental hazards")
		for label: String in HAZARD_VISITS:
			controls.button(label, _visit_hazard.bind(HAZARD_VISITS[label]))
		controls.note("Fixed layout, no monsters. Visit the B2 generator to energize its standing water.")
	elif scenario == FLOOD_SCENARIO:
		controls.section("Flooded rooms")
		controls.buttons([
			["Next flooded room", _visit_flood.bind(false)],
			["Next room with deep water", _visit_flood.bind(true)],
		])
		controls.readout("Deep water", _deep_water_readout)
		controls.note("No monsters or loot. Deep water kills. Without a print bed in this scene, you revive beside the pit.")
	elif scenario == OVERPRINT:
		overprint_stage = preload("res://tests/playgrounds/support/overprint_stage.gd").new()
		overprint_stage.name = "OverprintStage"
		overprint_stage.setup(self, controls)
		add_child(overprint_stage)
	elif scenario == ALARM:
		alarm_stage = preload("res://tests/playgrounds/support/alarm_stage.gd").new()
		alarm_stage.name = "AlarmStage"
		alarm_stage.setup(self, controls)
		add_child(alarm_stage)
	elif scenario == RAIN:
		rain_stage = preload("res://tests/playgrounds/support/rain_stage.gd").new()
		rain_stage.name = "RainStage"
		rain_stage.setup(self, controls)
		add_child(rain_stage)
	elif scenario == ENCOUNTER_BEHAVIOR:
		controls.section("Encounter behavior")
		controls.buttons([
			["Spawn dormant Raker", _spawn_behavior.bind(false, false)],
			["Spawn patrolling Raker", _spawn_behavior.bind(false, true)],
			["Spawn standby Black Apparition", _spawn_behavior.bind(true, false)],
			["Toggle flashlight", _toggle_behavior_flashlight],
			["Emit noise", _emit_behavior_noise],
		])
		controls.readout("Encounter state", _behavior_readout)
		controls.note("Spawning replaces the previous encounter. Use this readout to track an enemy through walls.")
	elif room_type.is_empty():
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
	elif STAIR_ROOMS.has(scenario):
		controls.section("Stairs")
		controls.readout("Under the stairs", func() -> String: return str(inside.rooms[1].get_meta(&"under_stairs")).capitalize())
		controls.buttons([["Upper door", _visit_stair_door.bind(&"upper")], ["Lower door", _visit_stair_door.bind(&"lower")]])
		controls.note("The seed changes the space below, broken treads, pipes, cables and stains. No loot or monsters.")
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
	if STAIR_ROOMS.has(scenario):
		_equip_flashlight()
		_visit_stair_door(&"upper")
		status.hide()
	elif not room_type.is_empty():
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
		inside.bind_player(player, null, seed_value, 1)
		if overprint_stage != null: overprint_stage.begin()
		if alarm_stage != null: alarm_stage.begin()
		if rain_stage != null: rain_stage.begin()
	print("BUNKER_PLAYGROUND: %s seed=%d" % [scenario, seed_value])
	if Gallery.active():
		status.hide()
		if overprint_stage == null or not overprint_stage.visit():
			Gallery.fail(get_tree(), "could not find a clear view of the Overprint")
			return
		player._toggle_flashlight()
		Gallery.aim(player, overprint_stage.actor.global_position + Vector3.UP * 0.75, 70.0)
		await Gallery.finish(get_window())
		return
	if "--replay" in OS.get_cmdline_user_args(): _replay.call_deferred()

func _furniture_fixture(seed_value: int, room_type: String) -> Dictionary:
	var profile := PoiInterior.PROFILE.duplicate() as InteriorProfile
	profile.rooms = [PoiInterior.PROFILE.room("entry"), PoiInterior.PROFILE.room(room_type)]
	var manifest := InteriorLayout.generate(seed_value, 2, profile, 1)
	return {"layout": manifest, "explored": [], "actors": [], "content": inside.content}

func _visit_stair_door(id: StringName) -> void:
	var room := inside.rooms[1]
	var door := room.global_transform * room.socket_transform(room.get_socket(id))
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	player.complete_world_transition(Transform3D(door.basis * Basis(Vector3.UP, PI), door.origin + door.basis.z * 0.9 + Vector3.UP * 0.08))

func _restart_with_seed(controls: PlaygroundControls, seed_value: int) -> void:
	if running: return
	Engine.set_meta(SEED_META, seed_value)
	controls.restart()

func _equip_flashlight() -> void:
	var torch := preload("res://props/flashlight.tscn").instantiate() as Item
	inside.entities.add_child(torch)
	torch.interact(player)

func _visit_hazard(kind: BunkerHazard.Kind) -> bool:
	for hazard in inside.hazards:
		if hazard.kind != kind: continue
		if kind == BunkerHazard.Kind.WATER and hazard.floor_index != 1: continue
		var sound := hazard.get_node("Sound") as AudioStreamPlayer3D
		var aim := sound.global_position
		if kind == BunkerHazard.Kind.WIRE: aim.y += 0.65
		if kind == BunkerHazard.Kind.COLLAPSE: aim.y -= 1.25
		var map := inside.navigation.get_navigation_map()
		var floor_y := inside.to_global(Vector3.DOWN * hazard.floor_index * inside.layout.floor_spacing).y
		var spot := Vector3.INF
		for offset: Vector3 in [Vector3(1.3, 0, 2.6), Vector3(-1.3, 0, 2.6), Vector3(0, 0, 2.6),
				Vector3(1, 0, 1.8), Vector3(-1, 0, 1.8), Vector3(0, 0, 1.8)]:
			var preferred := hazard.to_global(offset)
			preferred.y = floor_y
			var nearest := NavigationServer3D.map_get_closest_point(map, preferred)
			if nearest.distance_to(preferred) > 0.65: continue
			var eye := nearest + Vector3.UP * 1.5
			var ray := PhysicsRayQueryParameters3D.create(eye, aim.lerp(eye, 0.08), 1)
			if not inside.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): continue
			spot = nearest
			break
		if not spot.is_finite(): continue
		player.close_settings()
		player.camera.current = true
		player.set_physics_process(true)
		inspection_light.hide()
		player.complete_world_transition(Transform3D(hazard.global_basis, spot + Vector3.UP * 0.08))
		player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
		player.camera.look_at(aim)
		if not player._active_flashlight_state().get("on", false) and player.get_active_item_name() == ItemNames.FLASHLIGHT:
			player._toggle_flashlight()
		if kind == BunkerHazard.Kind.STEAM:
			hazard.phase = BunkerHazard.Phase.IDLE
			hazard.get_node("Particles").emitting = false
		hazard.advance()
		return true
	return false

## Face the next ceiling leak of one kind from a dry, clear spot nearby.
func _visit_leak(kind: String) -> bool:
	var choices := inside.leaks.filter(func(leak: BunkerDrip) -> bool: return _leak_kind(leak) == kind)
	if choices.is_empty(): return false
	leak_visit[kind] = (leak_visit.get(kind, -1) + 1) % choices.size()
	var leak: BunkerDrip = choices[leak_visit[kind]]
	var room := leak.get_parent() as PoiRoom
	var ground := leak.to_global(Vector3.DOWN * leak.drop)
	var map := inside.navigation.get_navigation_map()
	var spot := inside.navigation_anchor(inside.rooms.find(room))
	var best := INF
	for step in 16:
		var wanted := ground + Vector3.FORWARD.rotated(Vector3.UP, step * TAU / 16) * 2.2
		var near := NavigationServer3D.map_get_closest_point(map, wanted)
		if near.distance_to(wanted) >= best or not room.occupancy().has_point(room.to_local(near)): continue
		best = near.distance_to(wanted)
		spot = near
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	player.complete_world_transition(Transform3D(room.global_basis, Vector3(spot.x, room.global_position.y + 0.08, spot.z)))
	player.look_at(Vector3(ground.x, player.global_position.y, ground.z))
	player.camera.look_at(ground + Vector3.UP * 0.3)
	if room.get_meta(&"bunker_dark", false):
		if player.inventory.items.is_empty(): _equip_flashlight()
		if not player._active_flashlight_state().get("on", false): player._toggle_flashlight()
	return true

func _leak_kind(leak: BunkerDrip) -> String:
	if inside.flood_in(inside.rooms.find(leak.get_parent())) != null: return "flood"
	return "dry" if leak.has_node("Puddle") else "pool"

## Stand at the safe middle of the next flooded room, facing its pit when it has one.
func _visit_flood(deep: bool) -> bool:
	var choices := inside.floods.filter(func(flood: BunkerFlood) -> bool: return flood.pit.has_area() or not deep)
	if choices.is_empty(): return false
	flood_visit = (flood_visit + 1) % choices.size()
	var flood: BunkerFlood = choices[flood_visit]
	var spot := inside.navigation_anchor(flood.room_index)
	var aim := spot + flood.global_basis.z * 3.0
	if flood.pit.has_area(): aim = flood.to_global(Vector3(flood.pit.get_center().x, 0, flood.pit.get_center().y))
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	player.complete_world_transition(Transform3D(flood.global_basis, spot + Vector3.UP * 0.08))
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
	player.camera.look_at(aim)
	return true

func _deep_water_readout() -> String:
	if not is_instance_valid(player): return ""
	var flood := inside.flood_at(player.global_position)
	if flood == null: return "Not in a flooded room"
	if not flood.pit.has_area(): return "None in this room"
	var at := flood.to_local(player.global_position)
	var edge := Vector2(at.x, at.z).clamp(flood.pit.position, flood.pit.end)
	return "%.1f m away" % edge.distance_to(Vector2(at.x, at.z))

func _visit_generator(level: int) -> void:
	var generator := inside.generators[level]
	var aim := generator.to_global(Vector3(0, 0.58, 0.25))
	var spot := NavigationServer3D.map_get_closest_point(inside.navigation.get_navigation_map(),
		generator.to_global(Vector3(0, 0, 1.40)))
	player.close_settings()
	player.camera.current = true
	player.set_physics_process(true)
	inspection_light.hide()
	player.complete_world_transition(Transform3D(generator.global_basis, spot + Vector3.UP * 0.08))
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z))
	player.camera.look_at(aim)

func _hold_supply(scene: PackedScene) -> void:
	player.close_settings()
	if player.inventory.is_holding_large_item() and player.inventory.active_item().scene_path != scene.resource_path:
		player.drop_item()
	var slot: int = player.inventory.items.find_custom(func(item): return item.get("scene_path") == scene.resource_path)
	if slot < 0:
		slot = player.inventory.first_free_slot()
		var supply := scene.instantiate() as Item
		inside.entities.add_child(supply)
		supply.global_position = player.global_position + Vector3.UP
		supply.pickup(player)
		if not supply.is_queued_for_deletion():
			status.text = "Inventory full. The supply is at your feet."
			return
	player._set_active_slot(slot)

func _spawn_behavior(apparition: bool, patrolling: bool) -> bool:
	if running: return false
	var scene: PackedScene = load(BlackApparition.SCENE_PATH if apparition else "res://enemies/raker.tscn")
	var actor := scene.instantiate() as CharacterBody3D
	var shape := actor.get_node("CollisionShape3D" if apparition else "CollisionShape") as CollisionShape3D
	var bounds := shape.transform * shape.shape.get_debug_mesh().get_aabb()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(inside.layout.seed)
	var placement := Placement.new(inside, rng)
	var wake_range := maxf(inside.noise.rules.sight_wake_distance, inside.noise.rules.flashlight_wake_distance)
	for index in range(1, inside.rooms.size()):
		if not BunkerLighting.is_dark(inside.rooms[index]): continue
		var pose: Variant = placement.floor_pose(index, bounds, Vector3.ZERO, true)
		if pose == null: continue
		var landing := inside.navigation_anchor(index) + Vector3.UP * 0.08
		if (landing - pose.origin).slide(Vector3.UP).length() <= wake_range: continue
		var neighbor := -1
		if patrolling:
			var neighbors := inside.patrol_neighbors(index, pose.origin)
			if neighbors.is_empty(): continue
			neighbor = neighbors[0]
			landing = _patrol_observer(index, neighbor, pose.origin)
			if not landing.is_finite(): continue
		if is_instance_valid(behavior_actor): behavior_actor.free()
		player.close_settings()
		if player._active_flashlight_state().get("on", false): player._toggle_flashlight()
		actor.position = inside.entities.to_local(pose.origin)
		actor.set_meta("bunker_actor_id", "playground:behavior")
		if actor is Raker: BunkerContent.configure_monster(actor)
		inside.entities.add_child(actor)
		behavior_actor = actor
		if actor is BlackApparition:
			actor.prepare_bunker_spawn()
			actor.bind_bunker_player(player, inside)
		else:
			actor.configure_bunker_behavior(inside, index, neighbor, not patrolling)
		player.complete_world_transition(Transform3D(inside.rooms[index].global_basis, landing))
		# Face the fixture for orientation. For the apparition, face away so
		# opening the play view does not start the gaze trigger.
		var toward: Vector3 = (pose.origin - landing).slide(Vector3.UP)
		if not toward.is_zero_approx(): player.look_at(landing + toward * (-1.0 if apparition else 1.0))
		return true
	actor.free()
	status.text = "No encounter fixture fits this layout. Try the next seed."
	return false

func _patrol_observer(home: int, neighbor: int, spawn: Vector3) -> Vector3:
	var candidates := range(inside.rooms.size())
	candidates.sort_custom(func(a: int, b: int) -> bool:
		return inside.navigation_anchor(a).distance_squared_to(spawn) < inside.navigation_anchor(b).distance_squared_to(spawn))
	var space := inside.get_world_3d().direct_space_state
	for index: int in candidates:
		if index in [home, neighbor] or inside.floor_at(inside.rooms[index].global_position) != inside.floor_at(spawn): continue
		var point := inside.navigation_anchor(index) + Vector3.UP * 0.08
		var query := PhysicsRayQueryParameters3D.create(spawn + Vector3.UP, point + Vector3.UP, 1)
		if not space.intersect_ray(query).is_empty(): return point
	return Vector3.INF

func _toggle_behavior_flashlight() -> void:
	player.close_settings()
	player._toggle_flashlight()

func _emit_behavior_noise() -> void:
	player.close_settings()
	inside.noise.emit_noise(player.global_position, inside.noise.rules.running_loudness)

func _behavior_readout() -> String:
	if not is_instance_valid(behavior_actor): return "No encounter"
	var state: String
	if behavior_actor is Raker:
		var actor := behavior_actor as Raker
		if actor.bunker_behavior.dormant: state = "Dormant"
		elif actor.ai_state != Monster.State.WANDER: state = "Pursuit or search"
		elif actor.bunker_behavior.patrol_room >= 0: state = "Patrolling"
		else: state = "Awake"
	else:
		state = "Standby" if behavior_actor.phase == BlackApparition.Phase.OBSERVING else "Frenzied"
	for index in inside.rooms.size():
		if inside.room_contains(index, behavior_actor.global_position):
			return "%s · %s" % [state, inside.rooms[index].name]
	return state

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
	if event == Event.FALL:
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
