extends Node3D
## Look over the supervisor's network devices where the player meets them.
## The models have no game logic yet; this scene only lights them and draws sample screens.

const SCENARIOS: PackedStringArray = ["RV cab", "Dispatch room"]
const CAPTURES := "res://.godot/dispatch-network-captures/"

const SCREEN := preload("res://assets/models/dispatch_network/dispatch_screen.glb")
## A strike swaps the whole tube between inverse and normal on an even beat, then holds the list as long.
## The lamp blinks on the same beat throughout, so the cycle is an even number of beats.
const STRIKE_BEAT := 0.4
const STRIKE_SWAPS := 6
const STRIKE_HOLD := STRIKE_SWAPS
## Wall plate on the post between the left middle and left rear panels, in chassis space.
const SCREEN_MOUNT := Vector3(-1.8, 2.03, 2.0)
const SCREEN_BACK := 0.156 # Wall plate to the model's origin.
const STATIONS := [["K7", "NE", "104.2"], ["M3", "E", "98.6"], ["D9", "SW", "101.4"]]

const TERMINAL := preload("res://assets/models/dispatch_network/supervisor_terminal.glb")
const ROOM := Vector2(6, 6)
## Origin on the wall surface. 1.5 m stands the conduits on the floor and the tube just above eye height.
const TERMINAL_MOUNT := Vector3(0, 1.5, -ROOM.y * 0.5 + 0.24)
const DEMAND := [["CAR BATTERY", "x1"], ["BANDAGE", "x2"]]
const SPEECH := ["DELIVERY\nRECEIVED.", "COMMENDATION\n4812.", "NEW DEMANDS\nON FILE."]
const PHRASE := 1.8 # Seconds each phrase stays up; the voice fills the first part.
const VOICED := 0.8

const PORT := preload("res://assets/models/dispatch_network/delivery_port.glb")
const DOOR := preload("res://assets/models/dispatch_network/sealed_door.glb")
const WALL := 0.264 # Room edge to the lower wall's painted face.
const CONCRETE := 0.24 # And to the bare face above it.
const SUPPLIES := preload("res://core/dispatch/dispatch_profile.tres")
const BREECH := Vector3(0, 1.03, 0.46) # Middle of the port's chamber, in its own space.
const PORT_MOUNT := Vector3(-ROOM.x * 0.5 + WALL, 0, -0.9)
const DOOR_MOUNT := Vector3(ROOM.x * 0.5 - WALL, 0, -0.75)
## The port's flange, in its own space.
const PORT_TOP := Vector3(0, 1.82, 0.36)
const ENTRY := Vector3(ROOM.x * 0.5 - CONCRETE, 2.1, 0.35) # Where the tube goes into the wall.
## Delivery, in seconds: lever, hatch open, hatch closed, lever, launch, into the wall, light behind the door.
const LATCH := 0.25
const OPENED := 0.9
const CLOSING := 1.4
const LAUNCH := 2.5
const FLIGHT := 3.0
const SILENCE := 1.0
const LIGHT_HOLD := 0.9
const LIGHT_FADE := 0.35
const DELIVERY_END := LAUNCH + FLIGHT + SILENCE + LIGHT_HOLD + LIGHT_FADE + 0.2

var scenario := ""
var player: CharacterBody3D
var device: Node3D
var tube := DispatchTube.new()
var capturing := false
var clock := 0.0
var drawn := ""
var environment: Environment

var rv: Chassis
var strike := false
var sun: DirectionalLight3D
var daylight: Vector2

var room: PoiRoom
var glow: OmniLight3D
var trace: Control
var speaking := false
var port: Node3D
var door: Node3D
var run: TubeRun
var gap: StandardMaterial3D
var gap_energy: float
var gap_glow: OmniLight3D
var port_lens: StandardMaterial3D
var delivery := -1.0 ## Seconds since the lever moved, or below zero when idle.
var abandoned := false
var goods := "battery"
var placed: Node3D ## The same goods lying in the open port.
var torch: SpotLight3D ## Stands in for the player's flashlight in the dark station.


func _ready() -> void:
	get_window().title = "ApocalypseRV - Dispatch Network"
	set_process(false)
	scenario = PlaygroundControls.scenario("Dispatch room")
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.note("Model review only. The screens show sample data and the devices cannot be used yet.")
	if scenario == "RV cab": await _setup_cab(controls)
	else: await _setup_room(controls)
	set_process(true)
	print("DISPATCH_NETWORK_READY ", scenario)
	if "--capture" in OS.get_cmdline_user_args(): await _capture()


func _process(delta: float) -> void:
	if not capturing: _advance(delta)


func _advance(delta: float) -> void:
	clock += delta
	if scenario == "RV cab": _advance_cab()
	else:
		_advance_room()
		_advance_delivery(delta)


func _power(on: bool) -> void:
	tube.power(on)
	_advance(0.0)


# RV cab: the dispatch screen on its window post.


func _setup_cab(controls: PlaygroundControls) -> void:
	PlaygroundStage.flat_lot(self)
	for child in get_children():
		if child is WorldEnvironment: environment = child.environment
		if child is DirectionalLight3D: sun = child
	daylight = Vector2(environment.ambient_light_energy, sun.light_energy)
	rv = PlaygroundStage.parked_rv(self)
	device = SCREEN.instantiate()
	device.rotation.y = PI * 0.5
	device.position = SCREEN_MOUNT + Vector3.RIGHT * SCREEN_BACK
	rv.add_child(device)
	tube.attach(device)
	_power(true)
	for i in 60: await get_tree().physics_frame
	player = PlaygroundStage.player(self, rv.to_global(Vector3(-0.2, 0.55, 2.0)), PI * 0.5)
	controls.section("Dispatch screen")
	controls.toggle("Strike", false, _strike)
	controls.toggle("Powered", true, _power)
	controls.toggle("Night", false, _night)
	controls.button("Press repeat button", func(): tube.press(device.get_node("RepeatButton"), 0.005))


func _strike(on: bool) -> void:
	strike = on
	clock = 0.0
	_advance(0.0)


func _advance_cab() -> void:
	var beat := int(clock / STRIKE_BEAT) % (STRIKE_SWAPS + STRIKE_HOLD)
	var alarm := strike and beat < STRIKE_SWAPS
	var inverse := beat % 2 == 0
	var wanted := "alarm_%s" % inverse if alarm else "list_%s" % strike
	if wanted != drawn:
		drawn = wanted
		if alarm: _draw_alarm(inverse)
		else: _draw_stations()
	tube.lamp(inverse or not strike)


func _draw_alarm(inverse: bool) -> void:
	var ink := DispatchTube.BACK if inverse else DispatchTube.INK
	tube.clear(DispatchTube.INK if inverse else DispatchTube.BACK)
	tube.text("STRIKE", Vector2(28, 70), 158, ink)
	tube.text("LEVEL 1", Vector2(28, 262), 110, ink)


## Where to go, never what to bring: a station may ask for more than a line can hold.
func _draw_stations() -> void:
	tube.clear()
	tube.bar(Rect2(0, 0, 640, 96), DispatchTube.INK)
	tube.text("STRIKE" if strike else "QUOTA", Vector2(28, 4), 64, DispatchTube.BACK)
	tube.text("LEVEL 1" if strike else "2D 14:20", Vector2(28, 4), 64, DispatchTube.BACK, true)
	for i in STATIONS.size():
		var top := 100 + i * 124
		if i > 0: tube.bar(Rect2(28, top, 584, 4), DispatchTube.DIM)
		tube.text(STATIONS[i][0], Vector2(28, top - 5), 96, DispatchTube.INK)
		tube.text(STATIONS[i][1], Vector2(204, top + 7), 80, DispatchTube.INK)
		tube.text(STATIONS[i][2], Vector2(28, top + 7), 80, DispatchTube.DIM, true)


func _night(on: bool) -> void:
	environment.ambient_light_energy = daylight.x * (0.08 if on else 1.0)
	environment.background_energy_multiplier = 0.05 if on else 1.0
	sun.light_energy = daylight.y * (0.02 if on else 1.0)


# Dispatch room: the supervisor's terminal on a real shelter wall, under the shelter's own light.


func _setup_room(controls: PlaygroundControls) -> void:
	set_meta("entity_domain", true)
	environment = BunkerLighting.create_environment()
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var adaptation := NightVisionEffect.new()
	adaptation.profile = PoiInterior.DARK_ADAPTATION_PROFILE
	add_child(adaptation)
	room = preload("res://world/megashelter/megashelter_room.gd").new()
	room.room_id = &"dispatch"
	room.function_id = "dispatch"
	room.footprint = ROOM
	add_child(room)
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		if socket.socket_id == &"south": continue
		for path in socket.frame_nodes: socket.get_node(path).queue_free()
	room.call("finish_sealed_sockets", ["south"])
	MegashelterInteriorLighting.apply(room, null, false)
	device = TERMINAL.instantiate()
	device.position = TERMINAL_MOUNT
	add_child(device)
	tube.attach(device)
	# The glass itself casts nothing: this lights the cabinet's own face, the wall and the floor.
	# Without shadows, or the cabinet would black out the wall around itself.
	glow = OmniLight3D.new()
	glow.light_color = DispatchTube.INK
	glow.light_specular = 0.0
	glow.omni_range = 6.0
	glow.position = Vector3(0, 0.24, 0.62)
	device.add_child(glow)
	_setup_delivery()
	_power(true)
	player = PlaygroundStage.player(self, Vector3(0.2, 0.05, 0.6))
	torch = SpotLight3D.new()
	torch.light_color = Color("ffe9c4")
	torch.light_energy = 5.0
	torch.spot_range = 14.0
	torch.spot_angle = 34.0
	torch.shadow_enabled = true
	torch.position = Vector3(0.18, -0.15, 0)
	torch.visible = false
	player.camera.add_child(torch)
	for i in 10: await get_tree().physics_frame
	controls.section("Supervisor terminal")
	controls.button("Supervisor speaks", _speak)
	controls.button("Press repeat button", func():
		tube.press(device.get_node("RepeatButton"), 0.008)
		_speak())
	controls.toggle("Powered", true, _power)
	controls.toggle("Room light", true, _room_light)
	controls.section("Pneumatic delivery")
	var names := PackedStringArray()
	for recipe in SUPPLIES.demand_recipes: names.append(RecipeCatalog.find(recipe).display_name)
	controls.choice("Goods", names, SUPPLIES.demand_recipes.find(goods), func(index: int): _load(SUPPLIES.demand_recipes[index]))
	controls.button("Send a delivery", func(): delivery = 0.0)
	controls.toggle("Abandoned station", false, _abandon)


func _room_light(on: bool) -> void:
	for light: Light3D in room.find_children("*", "Light3D", true, false): light.visible = on
	for lamp: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
		lamp.visible = on


## The port, the tube around three walls and the door it ends beside.
func _setup_delivery() -> void:
	port = PORT.instantiate()
	port.position = PORT_MOUNT
	port.rotation.y = PI * 0.5
	add_child(port)
	port_lens = _own_material(port.get_node("PilotLens"))
	door = DOOR.instantiate()
	door.position = DOOR_MOUNT
	door.rotation.y = -PI * 0.5
	add_child(door)
	gap = _own_material(door.get_node("GapLight"))
	gap_energy = gap.emission_energy_multiplier
	gap_glow = OmniLight3D.new()
	gap_glow.light_color = gap.emission
	gap_glow.light_specular = 0.0
	gap_glow.omni_range = 3.0
	# Just behind the leaf's face, so the light reaches the floor and the tube but not the front of the door.
	gap_glow.position = Vector3(0, 0.45, 0.06)
	door.add_child(gap_glow)
	_solid(port, Vector3(0, 0.95, 0.36), Vector3(0.86, 1.9, 0.72))
	_solid(door, Vector3(0, 1.28, 0.08), Vector3(1.4, 2.56, 0.16))
	_solid(self, ENTRY + Vector3(-0.4, 0.45, 0), Vector3(0.8, 1.5, 0.6))
	_lay_tube()


func _lay_tube() -> void:
	if run: run.free()
	run = TubeRun.new()
	add_child(run)
	var top := room.clear_height - TubeRun.CEILING
	var from := port.transform * PORT_TOP
	var drop := ENTRY.x - TubeRun.BEND - 0.1
	run.lay(PackedVector3Array([from, Vector3(from.x, top, from.z), Vector3(from.x, top, 1.8), Vector3(drop, top, 1.8),
		Vector3(drop, top, ENTRY.z), Vector3(drop, ENTRY.y, ENTRY.z), ENTRY]),
		["glass", "glass", "broken" if abandoned else "glass", "steel", "steel", "steel"], room.clear_height)
	var kit := TubeRun.KIT.instantiate()
	var collar: MeshInstance3D = kit.get_node("Collar").duplicate()
	kit.free()
	collar.transform = Transform3D(Basis.looking_at(Vector3.RIGHT), ENTRY)
	run.add_child(collar)
	_load(goods)


func _load(recipe: String) -> void:
	goods = recipe
	var scene: PackedScene = load(RecipeCatalog.find(recipe).scene_path)
	run.load_goods(scene)
	if placed: placed.free()
	placed = TubeRun.fit(scene)
	placed.position = BREECH
	placed.visible = false
	port.add_child(placed)


func _abandon(on: bool) -> void:
	abandoned = on
	delivery = -1.0
	_lay_tube()
	_room_light(not on)
	_power(not on)
	torch.visible = on


func _solid(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	collision.position = at
	body.add_child(collision)
	parent.add_child(body)


func _own_material(part: MeshInstance3D) -> StandardMaterial3D:
	var material: StandardMaterial3D = part.get_active_material(0).duplicate()
	part.set_surface_override_material(0, material)
	return material


func _advance_delivery(delta: float) -> void:
	if delivery >= 0.0: delivery += delta
	if delivery > DELIVERY_END: delivery = -1.0
	var opened := smoothstep(LATCH, OPENED, delivery) - smoothstep(CLOSING, CLOSING + OPENED - LATCH, delivery)
	var freed := smoothstep(0.0, LATCH, delivery) - smoothstep(CLOSING + OPENED - LATCH, CLOSING + OPENED, delivery)
	port.get_node("Hatch").rotation.y = deg_to_rad(-105.0) * opened
	port.get_node("Lever").rotation.z = PI * 0.5 * freed
	var flight := (delivery - LAUNCH) / FLIGHT
	# Pressure drops while the goods travel and recovers behind the wall.
	var suction := smoothstep(LAUNCH - 0.2, LAUNCH, delivery) - smoothstep(LAUNCH + FLIGHT, LAUNCH + FLIGHT + 0.6, delivery)
	port.get_node("Needle").rotation.z = deg_to_rad(125.0 if not tube.powered else lerpf(-55.0, 60.0 + 4.0 * sin(clock * 31.0), suction))
	port_lens.emission_energy_multiplier = 1.0 if tube.powered and (flight < 0.0 or flight > 1.0 or int(delivery / 0.2) % 2 == 0) else 0.0
	placed.visible = delivery > OPENED - 0.1 and delivery < LAUNCH
	run.carry(flight * run.length if flight >= 0.0 and flight <= 1.0 else -10.0)
	var lit := delivery - (LAUNCH + FLIGHT + SILENCE)
	var shine := smoothstep(0.0, 0.06, lit) - smoothstep(LIGHT_HOLD, LIGHT_HOLD + LIGHT_FADE, lit)
	gap.emission_energy_multiplier = gap_energy * 2.0 * shine
	gap_glow.light_energy = 1.6 * shine


func _speak() -> void:
	speaking = true
	clock = 0.0
	_advance(0.0)


func _advance_room() -> void:
	if clock >= SPEECH.size() * PHRASE: speaking = false
	var phrase := int(clock / PHRASE)
	var wanted := "speech_%d" % phrase if speaking else "status"
	if wanted != drawn:
		drawn = wanted
		if speaking: _draw_speech(phrase)
		else: _draw_status()
	tube.lamp(not speaking or int(clock / 0.4) % 2 == 0)
	glow.light_energy = 0.0 if not tube.powered else (0.35 + 0.25 * _voice(clock) if speaking else 0.45)
	if speaking: trace.queue_redraw()


func _draw_status() -> void:
	tube.clear()
	tube.bar(Rect2(0, 0, 640, 96), DispatchTube.INK)
	tube.text("K7", Vector2(28, 4), 64, DispatchTube.BACK)
	tube.text("ONLINE", Vector2(28, 4), 64, DispatchTube.BACK, true)
	tube.text("DEMAND", Vector2(28, 106), 44, DispatchTube.DIM)
	for i in DEMAND.size():
		tube.text(DEMAND[i][0], Vector2(28, 160 + i * 78), 64, DispatchTube.INK)
		tube.text(DEMAND[i][1], Vector2(28, 160 + i * 78), 64, DispatchTube.INK, true)
	tube.bar(Rect2(28, 392, 584, 4), DispatchTube.DIM)
	tube.text("QUOTA", Vector2(28, 396), 56, DispatchTube.DIM)
	tube.text("2D 14:20", Vector2(28, 396), 56, DispatchTube.DIM, true)


## The words being spoken, over the level of the voice.
func _draw_speech(phrase: int) -> void:
	tube.clear()
	tube.text(SPEECH[phrase], Vector2(28, 34), 80, DispatchTube.INK)
	trace = Control.new()
	trace.draw.connect(_draw_trace)
	tube.page.add_child(trace)


func _draw_trace() -> void:
	var points := PackedVector2Array()
	for x in range(28, 613, 6):
		var at := clock - (612 - x) / 584.0 * 1.1 # The newest sound enters on the right.
		points.append(Vector2(x, 372 + 74 * _voice(at) * sin(at * 71.0) * (0.55 + 0.45 * sin(at * 23.7))))
	trace.draw_polyline(points, DispatchTube.INK, 6.0)


## Loudness of the sample voice, 0 to 1: flat syllables with a gap between phrases.
func _voice(at: float) -> float:
	if at < 0.0 or at >= SPEECH.size() * PHRASE or fmod(at, PHRASE) > PHRASE * VOICED: return 0.0
	return 0.35 + 0.65 * absf(sin(at * 9.4))


# Captures


func _capture() -> void:
	capturing = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES))
	HUDVisibility.set_cinematic(get_viewport(), true)
	player.visible = false
	var camera := Camera3D.new()
	camera.cull_mask = player.camera.cull_mask
	camera.fov = player.camera.fov
	camera.near = 0.025
	(rv if rv else self).add_child(camera)
	camera.make_current()
	if rv: await _capture_cab(camera)
	else: await _capture_room(camera)
	get_tree().quit(0)


func _capture_cab(camera: Camera3D) -> void:
	var eye: float = rv.to_local(player.camera.global_position).y
	# name, eye position, target, powered, night, strike
	for shot: Array in [
		["reading", Vector3(-0.75, eye, 1.95), SCREEN_MOUNT, true, false, false],
		["strike", Vector3(-0.75, eye, 1.95), SCREEN_MOUNT, true, false, true],
		["reading_far", Vector3(-0.2, eye, 1.95), SCREEN_MOUNT, true, false, false],
		["aisle", Vector3(0.35, eye, 0.7), SCREEN_MOUNT + Vector3(0, -0.25, 0), true, false, false],
		["from_driver", Vector3(-0.1, eye, -2.6), SCREEN_MOUNT, true, false, false],
		["side", Vector3(-1.05, eye - 0.1, 1.35), SCREEN_MOUNT, true, false, false],
		["off", Vector3(-0.95, eye, 2.35), SCREEN_MOUNT, false, false, false],
		["night", Vector3(0.1, eye, 1.4), SCREEN_MOUNT + Vector3(0, -0.15, 0), true, true, false],
	]:
		_aim(camera, shot[1], shot[2])
		_power(shot[3])
		_night(shot[4])
		_strike(shot[5])
		_advance(STRIKE_BEAT * (STRIKE_SWAPS + 0.5))
		await _save(shot[0])
	# One frame per beat, through the alarm and into the held list.
	_aim(camera, Vector3(-0.75, eye, 1.95), SCREEN_MOUNT)
	_power(true)
	_night(false)
	_strike(true)
	_advance(STRIKE_BEAT * 0.5)
	for frame in STRIKE_SWAPS + 2:
		await _save("strike_%02d" % frame)
		_advance(STRIKE_BEAT)


func _capture_room(camera: Camera3D) -> void:
	var eye: float = player.camera.global_position.y
	var tube_at := TERMINAL_MOUNT + Vector3(0, 0.28, 0.27)
	# name, eye position, target, powered, room light, seconds into the speech or -1
	for shot: Array in [
		["terminal", Vector3(0.0, eye, -1.7), TERMINAL_MOUNT + Vector3(0, 0.05, 0.2), true, true, -1.0],
		["terminal_reading", Vector3(0.0, eye, -2.1), tube_at, true, true, -1.0],
		["terminal_speaking", Vector3(0.0, eye, -2.1), tube_at, true, true, PHRASE * 1.6],
		["terminal_door", Vector3(0.6, eye, 2.3), TERMINAL_MOUNT, true, true, -1.0],
		["terminal_side", Vector3(1.35, eye, -2.3), TERMINAL_MOUNT + Vector3(0, 0.0, 0.1), true, true, -1.0],
		["terminal_grille", Vector3(-0.35, eye, -2.6), TERMINAL_MOUNT + Vector3(0, -0.2, 0.25), true, true, -1.0],
		["terminal_dark", Vector3(-1.5, eye, 0.6), TERMINAL_MOUNT, true, false, -1.0],
		["terminal_off", Vector3(0.7, eye, -1.9), TERMINAL_MOUNT, false, true, -1.0],
	]:
		_aim(camera, shot[1], shot[2])
		_room_light(shot[4])
		_power(shot[3])
		speaking = shot[5] >= 0.0
		clock = maxf(shot[5], 0.0)
		_advance(0.0)
		for i in 20: await get_tree().process_frame
		await _save(shot[0])
	await _capture_delivery(camera, eye)
	# The whole announcement and the return to the status page.
	_aim(camera, Vector3(0.0, eye, -2.0), tube_at + Vector3(0, -0.2, 0))
	_power(true)
	_speak()
	for frame in 44:
		await _save("speech_%02d" % frame)
		_advance(0.15)


func _capture_delivery(camera: Camera3D, eye: float) -> void:
	torch.reparent(camera, false)
	_power(true)
	_room_light(true)
	var glow_at := LAUNCH + FLIGHT + SILENCE + LIGHT_HOLD * 0.5
	# name, eye position, target, seconds into the delivery, abandoned, goods
	for shot: Array in [
		["port", Vector3(-0.7, eye, -0.5), PORT_MOUNT + Vector3(0.4, 1.15, 0), -1.0, false],
		["port_open", Vector3(-0.6, eye, -1.5), PORT_MOUNT + Vector3(0.5, 1.05, 0), (OPENED + CLOSING) * 0.5, false, "battery"],
		["port_gasoline", Vector3(-0.6, eye, -1.5), PORT_MOUNT + Vector3(0.5, 1.05, 0), (OPENED + CLOSING) * 0.5, false, "gasoline"],
		["tube_west", Vector3(1.0, eye, -0.9), Vector3(-2.3, 2.3, 0.3), LAUNCH + 0.15, false],
		["tube_battery", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), LAUNCH + FLIGHT * 0.53, false, "battery"],
		["tube_gasoline", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), LAUNCH + FLIGHT * 0.53, false, "gasoline"],
		["tube_bandage", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), LAUNCH + FLIGHT * 0.53, false, "bandage"],
		["tube_repair_kit", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), LAUNCH + FLIGHT * 0.53, false, "engine_repair_kit"],
		["door", Vector3(-0.6, eye, -0.3), Vector3(2.7, 1.6, -0.2), -1.0, false],
		["door_plate", Vector3(1.3, eye, -0.75), DOOR_MOUNT + Vector3(0, 1.5, 0), -1.0, false],
		["door_lit", Vector3(-0.6, eye, -0.3), Vector3(2.7, 1.6, -0.2), glow_at, false],
		["room_corner", Vector3(2.0, eye, 2.1), Vector3(-1.4, 1.7, -1.4), -1.0, false],
		["room_entry", Vector3(0.0, eye, 2.5), Vector3(0.0, 1.6, -1.0), -1.0, false],
		["abandoned_tube", Vector3(0.5, eye, 0.1), Vector3(0.0, 2.95, 1.8), -1.0, true],
		["abandoned_door", Vector3(-0.6, eye, 0.3), Vector3(2.7, 1.5, -0.2), -1.0, true],
	]:
		if shot[4] != abandoned: _abandon(shot[4])
		if shot.size() > 5 and shot[5] != goods: _load(shot[5])
		_aim(camera, shot[1], shot[2])
		delivery = shot[3]
		_advance(0.0)
		for i in 20: await get_tree().process_frame
		await _save(shot[0])
	_abandon(false)
	_load("battery")
	# The whole delivery, with the eye following the goods and then resting on the door.
	delivery = 0.0
	var look := PORT_MOUNT + Vector3(0.5, 1.2, 0)
	var frame := 0
	while delivery >= 0.0:
		var target := look
		if delivery > LAUNCH: target = run.at(clampf((delivery - LAUNCH) / FLIGHT, 0.0, 1.0) * run.length).origin
		if delivery > LAUNCH + FLIGHT: target = Vector3(2.7, 1.6, -0.3)
		look = look.lerp(target, 0.35)
		_aim(camera, Vector3(0.2, eye, -0.5), look)
		await _save("delivery_%03d" % frame)
		frame += 1
		_advance(0.1)


## Both points are in the space the camera sits in: the chassis or this scene.
func _aim(camera: Camera3D, from: Vector3, to: Vector3) -> void:
	var space := camera.get_parent() as Node3D
	camera.position = from
	camera.look_at(space.to_global(to), space.global_basis.y)


func _save(shot: String) -> void:
	for i in 3: await RenderingServer.frame_post_draw
	var path := CAPTURES + shot + ".png"
	print("CAPTURE: ", path, " ", error_string(get_viewport().get_texture().get_image().save_png(path)))
