extends Node3D
## The window visit on the production RV at night: force the face or only the prints at any
## window, then turn on the morning or the rain. Normal controls; the rest is in Esc, Playground.

const SCENARIOS := ["Flat lot", "Beside a bank"]
const NIGHT_HOUR := 23.0
const MORNING_HOUR := 9.0
const CLEAR := Vector3(1, 0, 0)
const HEAVY_RAIN := Vector3(0, 2, 0)
## Ground this high beside the left wall lets a person look in through those windows.
const BANK_HEIGHT := 1.75
const CAPTURES := "res://.godot/window-scare-captures/"

var controls := PlaygroundControls.new()
var rv: Chassis
var player: CharacterBody3D
var clock: WorldClock
var encounter: WindowScareEncounter
var windows: Array[String] = []
var _window := 0
var _result := ""

func _ready() -> void:
	get_window().title = "ApocalypseRV - Window Scare"
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	PlaygroundStage.flat_lot(self)
	for child in get_children():
		if child is WorldEnvironment: child.name = "WorldEnvironment"
		if child is DirectionalLight3D: child.name = "DirectionalLight3D"
	if scenario == SCENARIOS[1]:
		RoadsideKit.part(self, Vector3(8.0, BANK_HEIGHT, 30.0), Vector3(-6.15, BANK_HEIGHT * 0.5, 0.0), Color("4b4f3f"), true)
	var shell: Node3D = load("res://rv/starter_rv.tscn").instantiate()
	shell.position.y = 1.2
	rv = shell.get_node("Chassis")
	add_child(shell)
	rv.unlimited_power = true
	rv.set_handbrake(true)
	clock = WorldClock.new()
	clock.name = "WorldClock"
	add_child(clock)
	clock.running = false
	clock.weather.set_weather(CLEAR, true)
	clock.set_time(1, NIGHT_HOUR)
	var adaptation := Node3D.new()
	adaptation.name = "DarkAdaptation"
	adaptation.set_script(load("res://world/night_vision_effect.gd"))
	add_child(adaptation)
	for frame in Engine.physics_ticks_per_second * 2: await get_tree().physics_frame
	player = PlaygroundStage.player(self, rv.to_global(Vector3(0.0, 0.55, 1.2)), PI)
	player.name = "Player"
	encounter = WindowScareEncounter.new()
	encounter.name = "WindowScareEncounter"
	add_child(encounter)
	_build_controls(scenario)
	print("WINDOW SCARE scenario: ", scenario)
	if "--capture" in OS.get_cmdline_user_args(): _capture()

func _build_controls(scenario: String) -> void:
	var labels := PackedStringArray()
	var counts: Dictionary = {}
	for pane in RVWindowPanes.all(rv):
		windows.append(pane.id)
		var slot := pane.id.get_slice("/", 0)
		counts[slot] = counts.get(slot, 0) + 1
		labels.append("%s %d%s" % [RVStructureSlots.slot_info(slot).label, counts[slot], " (door)" if pane.leaf >= 0 else ""])
	_window = maxi(0, windows.find("right_1/Leaf0/WindowGlass"))
	controls.name = "PlaygroundControls"
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.section("Visit")
	controls.note("The clock is stopped. Choose a window, face away from it, then close the menu.")
	controls.choice("Window", labels, _window, func(index: int): _window = index)
	controls.buttons([["Visit", func(): _force(false)], ["Prints only", func(): _force(true)]])
	controls.readout("Result", func() -> String: return _result if not _result.is_empty() else WindowScareEncounter.Phase.keys()[encounter.phase].capitalize())
	controls.readout("Prints", func() -> String: return str(encounter.prints.size()))
	controls.section("Conditions")
	controls.buttons([["Night", func(): clock.set_time(clock.day_number(), NIGHT_HOUR)], ["Morning", func(): clock.set_time(clock.day_number(), MORNING_HOUR)]])
	controls.toggle("Heavy rain", false, func(on: bool): clock.weather.set_weather(HEAVY_RAIN if on else CLEAR, true))
	controls.toggle("Run the clock", false, func(on: bool): clock.running = on)
	controls.buttons([["Cabin light", func(): rv.toggle_interior_light("cabin")], ["Headlights", func(): rv.headlights_requested = not rv.headlights_requested]])

func _force(prints_only: bool) -> void:
	_result = encounter.force(windows[_window], prints_only)

func _look_at_window(id: String, from: Vector3) -> void:
	var spot := _spot(id)
	player.global_position = rv.to_global(from)
	player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	var target: Vector3 = spot.pane.pose() * Vector3(spot.face.x, spot.face.y, 0.0)
	for step in 4: # The camera sits ahead of the axis the body turns on.
		var way: Vector3 = target - player.camera.global_position
		player.rotation.y = atan2(-way.x, -way.z)
		player.camera.rotation.x = atan2(way.y, Vector2(way.x, way.z).length())

func _spot(id: String) -> Dictionary:
	for pane in RVWindowPanes.all(rv):
		if pane.id == id: return encounter.spot_at(rv, pane, player, [] as Array[Light3D])
	return {}

func _shot(label: String) -> void:
	for frame in 2: await RenderingServer.frame_post_draw
	var path := CAPTURES + label + ".png"
	var image := get_viewport().get_texture().get_image()
	image.resize(1280, 1280 * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.save_png(path)
	print("CAPTURE: ", path)

func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(CAPTURES)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for pane in RVWindowPanes.all(rv):
		var spot := _spot(pane.id)
		print("WINDOW ", pane.id, " ", "none" if spot.is_empty() else "%s foot %s face %s palms %d" % [RVWindowVisitor.Reach.keys()[spot.reach], spot.foot, spot.face, spot.palms.size()])
	for view: Array in [["door", "right_1/Leaf0/WindowGlass", Vector3(0.3, 0.55, 0.3)], ["windscreen", "front/Windshield", Vector3(0.3, 0.55, -3.6)], ["side", "left_1/Window-0.96", Vector3(-0.4, 0.55, -0.9)]]:
		if _spot(view[1]).is_empty(): continue
		clock.set_time(1, NIGHT_HOUR)
		await _look_at_window(view[1], view[2])
		# Let the eyes get used to the dark.
		for frame in Engine.physics_ticks_per_second * 4: await get_tree().physics_frame
		_result = encounter.force(view[1], false)
		if not _result.is_empty(): push_error(_result)
		for frame in 70: await get_tree().physics_frame
		if encounter.visitor != null: print("DEEPEST ", view[0], " ", encounter.visitor.deepest(), " skull ", encounter.visitor._skull())
		await _shot(view[0])
		while encounter.phase == WindowScareEncounter.Phase.LOOK: await get_tree().physics_frame
		for frame in 24: await get_tree().physics_frame
		await _shot(view[0] + "-leaving")
		while encounter.phase != WindowScareEncounter.Phase.NONE: await get_tree().physics_frame
		clock.set_time(2, MORNING_HOUR)
		for frame in 30: await get_tree().physics_frame
		await _shot(view[0] + "-morning")
	get_tree().quit()
