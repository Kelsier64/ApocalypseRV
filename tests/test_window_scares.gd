extends SceneTree
## The night visit at the RV's windows, on the production RV, player and clock.

const PLAYGROUND := preload("res://tests/playgrounds/window_scare_playground.tscn")
const WAIT := preload("res://tests/support/test_wait.gd")
const DOOR := "right_1/Leaf0/WindowGlass"
const WINDSCREEN := "front/Windshield"
const SIDE := "left_1/Window-0.96"
const REAR_WALL := "left_2"
const CONTACT_TOLERANCE := 0.004

var failures: Array[String] = []
var stage: Node3D
var rv: Chassis
var player: CharacterBody3D
var clock: WorldClock
var encounter: WindowScareEncounter

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func ticks(seconds: float) -> int:
	return ceili(seconds * Engine.physics_ticks_per_second)

func pause(seconds: float) -> void:
	for tick in ticks(seconds): await physics_frame

func open_stage() -> void:
	if is_instance_valid(stage):
		stage.queue_free()
		await process_frame
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	current_scene = stage
	check(await WAIT.until(self, func() -> bool: return is_instance_valid(stage.encounter) and not stage.windows.is_empty(), 60000, true), "The playground opens")
	rv = stage.rv
	player = stage.player
	clock = stage.clock
	encounter = stage.encounter

func pane(id: String) -> RVWindowPanes.Pane:
	for option in RVWindowPanes.all(rv):
		if option.id == id: return option
	return null

func spot(id: String) -> Dictionary:
	var option := pane(id)
	return encounter.spot_at(rv, option, player, encounter._outside_lights(rv, player)) if option != null else {}

func reach(id: String) -> int:
	return spot(id).get("reach", -1)

func bodies() -> int:
	return root.find_children("*", "RVWindowVisitor", true, false).size()

func face_towards(point: Vector3) -> void:
	for step in 4:
		var way: Vector3 = point - player.camera.global_position
		player.rotation.y = atan2(-way.x, -way.z)
		player.camera.rotation.x = atan2(way.y, Vector2(way.x, way.z).length())

func enter_cabin(at := Vector3(0.2, 0.55, 0.3)) -> void:
	player.global_position = rv.to_global(at)
	player.velocity = Vector3.ZERO
	player.camera.rotation.x = 0.0
	await pause(0.1)

## The first night from `first` on whose draw matches.
func find_night(first: int, comes: bool, prints_only: bool) -> Dictionary:
	for night in range(first, first + 400):
		var plan := WindowScareEncounter.plan(encounter._world_field(), night)
		if (plan.roll < WindowScareEncounter.nightly_chance(player)) != comes: continue
		if comes and plan.prints_only != prints_only: continue
		return plan
	return {}

func set_elapsed(seconds: float) -> void:
	clock.elapsed_seconds = seconds
	clock.apply_time()

func run() -> void:
	await open_stage()
	check_plan()
	check_reach()
	await check_contact()
	await check_natural_night()
	await check_company()
	await check_quiet_nights()
	await check_breaking_off()
	await check_light_and_ground()
	await check_rain()
	check(FileAccess.get_file_as_string("res://world/main_world.tscn").contains("world/window_scare_encounter.gd"), "The main world runs the encounter")
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: window scares")
	stage.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func check_plan() -> void:
	var field: WorldField = encounter._world_field()
	var nights := 4000
	var visits := 0
	var silent := 0
	for night in nights:
		var plan := WindowScareEncounter.plan(field, night)
		if plan.roll < WindowScareEncounter.nightly_chance(player):
			visits += 1
			if plan.prints_only: silent += 1
	var share := visits / float(nights)
	check(absf(share - WindowScareEncounter.NIGHT_CHANCE) < 0.03, "Nights with a visit follow the chance: %.3f" % share)
	check(silent > 0 and silent < visits, "Some visits only leave prints")
	check(WindowScareEncounter.plan(field, 7) == WindowScareEncounter.plan(field, 7), "A night's draw is fixed by the seed")
	var other := WorldField.new()
	other.world_seed = field.world_seed + 1
	check(WindowScareEncounter.plan(other, 7) != WindowScareEncounter.plan(field, 7), "Another world draws differently")
	check(WindowScareEncounter.night_of(clock.DAY_SECONDS * 1.9) == WindowScareEncounter.night_of(clock.DAY_SECONDS * 2.1), "One night spans midnight")
	for edge in [WindowScareEncounter.EARLIEST, WindowScareEncounter.LATEST]:
		set_elapsed(clock.DAY_SECONDS * 1.5 + edge)
		check(clock.daylight() <= 0.0, "Visits only fall due in full dark")

func check_reach() -> void:
	var glass := 0
	for mesh: MeshInstance3D in rv.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh is BoxMesh and mesh.mesh.surface_get_material(0) == RVWindowPanes.GLASS: glass += 1
	check(RVWindowPanes.all(rv).size() == glass and glass > 0, "Every real pane is listed, and nothing else")
	check(reach(DOOR) == RVWindowVisitor.Reach.FACE, "Someone on the side ladder is level with the door window")
	check(reach(WINDSCREEN) == RVWindowVisitor.Reach.FACE, "Someone on the engine hatch is level with the windscreen")
	check(reach(SIDE) == RVWindowVisitor.Reach.HANDS, "Level ground is too low for a face at the side windows")
	var option := pane(DOOR)
	var dry := func(_at: Vector3) -> float: return -INF
	check(not is_nan(RVWindowPanes.footing(rv, option, 0.0, player, dry)), "There is footing outside the door")
	var flood := func(at: Vector3) -> float: return at.y + 1.0
	check(is_nan(RVWindowPanes.footing(rv, option, 0.0, player, flood)), "Nobody stands in deep water")

func check_contact() -> void:
	set_elapsed(clock.DAY_SECONDS * 0.96)
	for id in [DOOR, WINDSCREEN, SIDE]:
		await enter_cabin()
		face_towards(pane(id).pose().origin)
		check(encounter.force(id, false) == "", "A visit can be forced at " + id)
		if encounter.visitor == null: continue
		for mesh: MeshInstance3D in encounter.visitor.find_children("*", "MeshInstance3D", true, false):
			check(mesh.layers & (preload("res://rv/vehicle_mirrors.gd").SIDE_CULL_MASK | preload("res://rv/vehicle_mirrors.gd").INTERIOR_CULL_MASK) == 0, "No mirror draws the body")
			check(mesh.layers & player.camera.cull_mask != 0, "The player's own view draws the body")
		check(encounter.visitor.find_children("*", "CollisionObject3D", true, false).is_empty(), "The body cannot be touched")
		var eyes := [Vector3(0.0, 0.0, 1.0), Vector3(1.5, 0.6, 0.6), Vector3(-1.5, -0.4, 0.6)]
		for eye: Vector3 in eyes:
			for step in 60: encounter.visitor.pose(0.05, encounter.visitor.to_global(eye))
			var front := encounter.visitor.deepest()
			check(front <= 0.0 and front > -CONTACT_TOLERANCE, "Pressed on the glass and not through it at %s: %.4f" % [id, front])
		encounter._end()
		check(bodies() == 0 and encounter.phase == WindowScareEncounter.Phase.NONE, "An ended visit leaves no body")
	clear_prints()

func clear_prints() -> void:
	for mark in encounter.prints:
		if is_instance_valid(mark): mark.free()
	encounter.prints.clear()

func check_natural_night() -> void:
	var plan := find_night(3, true, false)
	await enter_cabin()
	face_towards(rv.to_global(Vector3(-1.9, 1.9, 0.3)))
	set_elapsed(plan.due - 600.0)
	await pause(WindowScareEncounter.SETTLE_SECONDS + 1.0)
	check(encounter.phase == WindowScareEncounter.Phase.NONE and encounter.prints.is_empty(), "Nothing before the visit is due")
	set_elapsed(plan.due + 60.0)
	await pause(WindowScareEncounter.SETTLE_SECONDS * 0.5)
	check(encounter.phase == WindowScareEncounter.Phase.NONE, "The cabin has to be quiet for a while first")
	check(await WAIT.until(self, func() -> bool: return encounter.phase == WindowScareEncounter.Phase.WAIT, 30000, true), "The visit comes on its night")
	if encounter.visitor == null: return
	check(not encounter._pane_in_view(player.camera, encounter.pane), "It starts at a window the player is not looking at")
	check(encounter.visitor.withdrawn == 0.0 and absf(encounter.visitor.deepest()) < CONTACT_TOLERANCE, "It is against the glass from the first moment")
	await pause(0.5)
	check(encounter.phase == WindowScareEncounter.Phase.WAIT, "It waits for the player to turn")
	face_towards(encounter.visitor.witness_point())
	check(await WAIT.until(self, func() -> bool: return encounter.phase == WindowScareEncounter.Phase.LOOK, 10000, true), "Turning to the window meets it")
	await pause(WindowScareEncounter.LOOK_SECONDS * 0.8)
	check(encounter.phase == WindowScareEncounter.Phase.LOOK, "It looks back for about two seconds")
	var expected := encounter._palms.size()
	check(await WAIT.until(self, func() -> bool: return encounter.phase == WindowScareEncounter.Phase.NONE, 10000, true), "It withdraws")
	check(bodies() == 0 and encounter.prints.size() == expected and expected > 0, "Only its handprints stay")
	await pause(WindowScareEncounter.SETTLE_SECONDS + 3.0)
	check(encounter.phase == WindowScareEncounter.Phase.NONE and encounter.prints.size() == expected, "Once per night at most")
	check(encounter.spent_night == plan.night, "The night is spent")
	clear_prints()

## The visit belongs to one cabin. Whoever is in it may notice, and nobody outside may see it.
func check_company() -> void:
	set_elapsed(clock.DAY_SECONDS * 0.96)
	var mate: CharacterBody3D = load("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	mate.position = rv.to_global(Vector3(0.0, 0.55, 1.4))
	stage.add_child(mate)
	await enter_cabin()
	face_towards(rv.to_global(Vector3(-1.9, 1.9, 0.3)))
	await pause(0.2)
	check(encounter._occupied_rv(mate) == rv, "The teammate is in the cabin")
	check(encounter.force(DOOR, false) == "", "A visit can be forced with two aboard")
	if encounter.visitor != null:
		var witness := encounter.visitor.witness_point()
		for step in 4:
			mate.camera.look_at(witness)
			await physics_frame
		check(await WAIT.until(self, func() -> bool: return encounter.phase == WindowScareEncounter.Phase.LOOK, 3000, true) and encounter._watcher == mate, "It looks back at the teammate who noticed it")
		encounter._end()
	var spots := spot(DOOR)
	check(not spots.is_empty() and encounter._others_watch(rv, player, spots), "It does not start at a window a teammate is looking at")
	mate.set_physics_process(false)
	mate.body_collision_shape.disabled = true # The jump outside would fling the RV.
	await physics_frame
	await physics_frame
	mate.global_position = pane(DOOR).pose() * Vector3(0.0, 0.0, -7.0)
	mate.global_position.y = 0.3
	mate.camera.look_at(pane(DOOR).pose().origin + Vector3.UP * 10.0 + pane(DOOR).pose().basis.z * -20.0)
	await pause(0.1)
	var refused := encounter.force(DOOR, false)
	check(refused == "" and encounter.visitor != null, "It can come while a teammate outside looks away: " + refused)
	await pause(0.1)
	check(bodies() == 1, "It stays while nobody outside sees it")
	mate.camera.look_at(pane(DOOR).pose().origin)
	await process_frame
	await process_frame
	check(bodies() == 0 and encounter.phase == WindowScareEncounter.Phase.NONE, "It is gone once a teammate outside sees it")
	mate.queue_free()
	await process_frame
	clear_prints()

func check_quiet_nights() -> void:
	var quiet := find_night(20, false, false)
	await enter_cabin()
	face_towards(rv.to_global(Vector3(-1.9, 1.9, 0.3)))
	set_elapsed(quiet.due + 60.0)
	await pause(WindowScareEncounter.SETTLE_SECONDS + 2.0)
	check(encounter.phase == WindowScareEncounter.Phase.NONE and encounter.prints.is_empty(), "Most nights nothing happens")

	var plan := find_night(40, true, false)
	player.global_position = rv.to_global(Vector3(8.0, 0.0, 0.0))
	player.global_position.y = 0.3
	set_elapsed(plan.due + 60.0)
	await pause(WindowScareEncounter.SETTLE_SECONDS + 2.0)
	check(encounter.phase == WindowScareEncounter.Phase.NONE and encounter.prints.is_empty(), "Nothing happens while the player is outside")

	await enter_cabin()
	check(encounter._settled(rv, player), "A parked RV qualifies")
	rv._road_speed = WindowScareEncounter.MAX_SPEED * 1.5
	check(not encounter._settled(rv, player), "A moving RV does not")
	rv._road_speed = 0.0
	set_elapsed((plan.night + 1) * clock.DAY_SECONDS + 9.0 * 3600.0)
	check(not encounter._due(clock, player), "Never by day")
	check(encounter.force(DOOR, false) != "" and bodies() == 0, "Not even forced by day")

	var silent := find_night(60, true, true)
	face_towards(rv.to_global(Vector3(-1.9, 1.9, 0.3)))
	set_elapsed(silent.due + 60.0)
	check(await WAIT.until(self, func() -> bool:
		check(bodies() == 0, "A prints-only night shows no body")
		return not encounter.prints.is_empty(), 30000, true), "A prints-only night still leaves prints")
	clear_prints()

	# Asleep: whatever the draw, only the prints are there in the morning.
	var asleep := find_night(silent.night + 1, true, false)
	set_elapsed(asleep.due + 60.0)
	var pretend := CanvasLayer.new()
	encounter._search = 0.0
	player.sleep._layer = pretend
	encounter._physics_process(1.0 / Engine.physics_ticks_per_second)
	player.sleep._layer = null
	pretend.free()
	check(bodies() == 0 and not encounter.prints.is_empty() and encounter.spent_night == asleep.night, "A sleeper only finds prints")
	clear_prints()

func start_at(id: String) -> bool:
	set_elapsed(clock.DAY_SECONDS * 100.96)
	await enter_cabin()
	face_towards(pane(id).pose().origin)
	var refused := encounter.force(id, false)
	check(refused == "", "Forced visit at %s: %s" % [id, refused])
	await pause(0.3)
	return encounter.visitor != null

func check_breaking_off() -> void:
	if await start_at(DOOR):
		player.global_position = rv.to_global(Vector3(3.2, 0.6, 0.0))
		await process_frame
		await process_frame
		check(bodies() == 0 and encounter.phase == WindowScareEncounter.Phase.NONE, "Stepping out finds nobody")
		check(not encounter.prints.is_empty(), "Its prints are on the glass all the same")
	clear_prints()
	if await start_at(DOOR):
		pane(DOOR).panel.toggle_leaf(0)
		await process_frame
		await process_frame
		check(bodies() == 0, "Opening that door finds nobody")
		await pause(2.0)
		check(reach(DOOR) < 0, "An open door is no window")
		pane(DOOR).panel.toggle_leaf(0)
		await pause(2.5)
	clear_prints()
	if await start_at(WINDSCREEN):
		rv.headlights_requested = true
		await pause(0.2)
		check(bodies() == 0, "The headlights show nobody in front")
		check(reach(WINDSCREEN) < 0, "Nobody comes to the windscreen in the beams")
		rv.headlights_requested = false
		await pause(0.2)
	clear_prints()
	if await start_at(WINDSCREEN):
		clock.set_time(clock.day_number(), 12.0)
		await process_frame
		await process_frame
		check(bodies() == 0, "Daylight ends it")
	clear_prints()
	if await start_at(SIDE):
		var slots: RVStructureSlots = rv.get_node("StructureSlots")
		slots.panel(SIDE.get_slice("/", 0)).take_damage(100000.0)
		check(bodies() == 0, "Breaking the wall takes the body with it at once")
		await pause(0.2)
		check(encounter.prints.is_empty(), "Broken glass keeps no prints")
		check(pane(SIDE) == null, "A missing panel has no window")
		check(spot(REAR_WALL + "/Window-0.96").is_empty(), "The gap would show a body at the next window")
		check(not spot(DOOR).is_empty(), "The other walls are not affected")
		var next := slots.panel("right_2")
		next.set_health(next.max_health * RVWindowPanes.MIN_HEALTH_SHARE * 0.8)
		check(spot("right_2/Window-0.96").is_empty(), "Shattered glass is not used")
	await open_stage()

func check_light_and_ground() -> void:
	set_elapsed(clock.DAY_SECONDS * 0.96)
	await enter_cabin()
	var door := pane(DOOR)
	var lamp := OmniLight3D.new()
	lamp.light_energy = 6.0
	lamp.omni_range = 9.0
	stage.add_child(lamp)
	lamp.global_position = door.pose() * Vector3(0.0, 0.4, -4.0)
	await pause(0.1)
	check(lamp.is_in_group(Groups.LOCAL_LIGHTS) and spot(DOOR).is_empty(), "Nobody comes to a window lit from outside")
	lamp.free()
	check(not spot(DOOR).is_empty(), "It is dark again")

	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 6.0, 14.0)
	shape.shape = box
	wall.add_child(shape)
	stage.add_child(wall)
	wall.global_position = rv.to_global(Vector3(2.7, 1.0, 0.0))
	await pause(0.1)
	check(spot(DOOR).is_empty() and spot("right_2/Window-0.96").is_empty(), "A wall beside the RV leaves no room")
	wall.free()
	await pause(0.1)

	rv.get_node("SideDoorLadder").free()
	await pause(0.1)
	check(reach(DOOR) == RVWindowVisitor.Reach.HANDS, "Without the ladder only hands get up to the door window")

	# Raised ground beside the left wall, high enough to look in from.
	var ground := StaticBody3D.new()
	var block := CollisionShape3D.new()
	var bank := BoxShape3D.new()
	bank.size = Vector3(4.0, 1.0, 14.0)
	block.shape = bank
	ground.add_child(block)
	stage.add_child(ground)
	var side := pane(SIDE)
	var eye_level := side.pose().origin.y - RVWindowVisitor.FACE_HEIGHT
	ground.global_position = Vector3(rv.global_position.x - 4.15, eye_level - bank.size.y * 0.5, rv.global_position.z)
	await pause(0.1)
	check(reach(SIDE) == RVWindowVisitor.Reach.FACE, "A bank beside the RV brings a face to the side window")
	ground.free()

func check_rain() -> void:
	set_elapsed(clock.DAY_SECONDS * 0.96)
	clock.weather_running = false # A natural segment could bring its own rain.
	clock.weather.set_weather(stage.CLEAR, true)
	await enter_cabin()
	var before := spot(DOOR)
	check(encounter.force(DOOR, true) == "" and bodies() == 0 and not encounter.prints.is_empty(), "Prints can be left without a body")
	if encounter.prints.is_empty(): return
	var mark: RVWindowPrint = encounter.prints[0]
	check(mark.get_parent() == pane(DOOR).glass, "The print moves with its glass")
	check(spot(DOOR).get("palms") == before.palms, "Old prints do not keep anyone from the same window")
	var flat: Vector3 = pane(DOOR).pose().affine_inverse() * mark.global_position
	check(flat.z < 0.0 and flat.z > -0.01, "The print is on the outer face")
	for step in 30:
		clock.advance_game_seconds(WindowScareEncounter.MAX_RAIN_STEP, 0.0)
		await physics_frame
	check(is_instance_valid(mark) and mark.wash == 0.0, "Prints last in dry weather")

	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 0.2, 30.0)
	shape.shape = box
	roof.add_child(shape)
	stage.add_child(roof)
	roof.global_position = rv.to_global(Vector3(0.0, 7.0, 0.0))
	clock.weather.set_weather(Vector3(0, 1, 0), true)
	await pause(0.1)
	clock.advance_game_seconds(600.0, 0.0)
	await physics_frame
	await physics_frame
	check(mark.wash == 0.0, "Rain does not reach glass under a roof")
	roof.free()
	await pause(0.1)
	mark.wash = 0.0
	clock.advance_game_seconds(600.0, 0.0)
	await physics_frame
	await physics_frame
	var light := mark.wash
	check(light > 0.0 and light < 1.0, "Light rain starts to wash the prints")
	mark.wash = 0.0
	clock.weather.set_weather(stage.HEAVY_RAIN, true)
	clock.advance_game_seconds(600.0, 0.0)
	await physics_frame
	await physics_frame
	check(mark.wash > light * 1.5, "Heavy rain washes faster")
	for step in 12:
		clock.advance_game_seconds(WindowScareEncounter.MAX_RAIN_STEP, 0.0)
		await physics_frame
	await process_frame
	check(encounter.prints.is_empty() and not is_instance_valid(mark), "Rain washes them off in the end")
