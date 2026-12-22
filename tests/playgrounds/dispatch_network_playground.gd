extends Node3D
## Look over the supervisor's network devices where the player meets them.
## The models have no game logic yet; this scene only lights them and draws sample screens.

const SCENARIOS: PackedStringArray = ["RV cab", "Dispatch room", "Shelter roof", "Strike"]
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
const WALL_MOUNT := Vector3(0, 0, -ROOM.y * 0.5 + 0.24) # The machine wall, on the floor at the wall.
const TERMINAL_MOUNT := WALL_MOUNT + MachineWall.BAY
const FITTINGS := preload("res://assets/models/dispatch_network/dispatch_fittings.glb")
const WEAR := preload("res://assets/models/dispatch_network/floor_wear.gdshader")
const MASK := preload("res://assets/models/gas_mask/gas_mask.glb")
const LAMP_MOUNT := Vector3(0, 3.12, -0.85) # The bulb over the dais.
const CHAIR_MOUNT := Vector3(1.35, 0, 0.45)
const RAIL_MOUNT := Vector3(-ROOM.x * 0.5 + WALL, 1.79, 0.95)
const HOOKS := 9
const HOOK_PITCH := 0.28
const MASK_DROP := Vector3(0, -0.105, 0.115) # From the hook to the mask's middle, in the rail's space.
const CEILING_DIM := 0.42 # The ceiling lamp is failing; the lamp over the dais carries the room.
const TASK_LIGHT := 14.0
const BEACON_MOUNT := Vector3(ROOM.x * 0.5 - 0.47, 1.42, ROOM.y * 0.5 - 0.78) # The corner pier behind the entrance, on its inner face.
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
var site: Node3D ## Only in the outdoor scenarios.

var rv: Chassis
var strike := false
var sun: DirectionalLight3D
var daylight: Vector2

var room: PoiRoom
var glow: OmniLight3D
var trace: Control
var wall: MachineWall
var task: SpotLight3D
var bulb: StandardMaterial3D
var rail_glow: OmniLight3D
var masks: Array[Node3D] = []
var awake := 1.0 ## 0 in a dead station; runs to 1 as the relays come up.
var room_lit := true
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
var torch_wanted := true
var beacon: BeaconBox


func _ready() -> void:
	get_window().title = "ApocalypseRV - Dispatch Network"
	set_process(false)
	scenario = PlaygroundControls.scenario("Dispatch room")
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.note("Model review only. The screens show sample data and the devices cannot be used yet.")
	if scenario == "RV cab": await _setup_cab(controls)
	elif scenario in ["Shelter roof", "Strike"]:
		tube.page.free() # No screen out here.
		tube.free()
		site = TowerSite.new() if scenario == "Shelter roof" else StrikeSite.new()
		add_child(site)
		await site.setup(controls)
		player = site.player
	else: await _setup_room(controls)
	set_process(true)
	print("DISPATCH_NETWORK_READY ", scenario)
	if "--capture" in OS.get_cmdline_user_args(): await _capture()


func _process(delta: float) -> void:
	if not capturing: _advance(delta)


func _advance(delta: float) -> void:
	clock += delta
	if site: site.advance(delta)
	elif rv: _advance_cab()
	else:
		if not abandoned and awake < 1.0:
			awake = minf(awake + delta / MachineWall.WAKE, 1.0)
			_light_room()
			if awake == 1.0: _power(true)
		_advance_room()
		_advance_delivery(delta)
		# The beacon gives up its job when the station is back.
		beacon.advance(delta, awake < 1.0)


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
	wall = MachineWall.new()
	wall.position = WALL_MOUNT
	add_child(wall)
	_furnish()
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
	glow.position = Vector3(0, 0.3, 0.82)
	device.add_child(glow)
	_setup_delivery()
	beacon = BeaconBox.new()
	beacon.position = BEACON_MOUNT
	beacon.rotation.y = PI
	add_child(beacon)
	_solid(beacon, Vector3(0, -0.07, 0.085), Vector3(0.33, 0.75, 0.17))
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
	controls.button("Station comes online", _come_online)
	controls.section("Pneumatic delivery")
	var names := PackedStringArray()
	for recipe in SUPPLIES.demand_recipes: names.append(RecipeCatalog.find(recipe).display_name)
	controls.choice("Goods", names, SUPPLIES.demand_recipes.find(goods), func(index: int): _load(SUPPLIES.demand_recipes[index]))
	controls.button("Send a delivery", func(): delivery = 0.0)
	controls.toggle("Abandoned station", false, _abandon)
	controls.toggle("Flashlight in the dark", true, func(on: bool):
		torch_wanted = on
		torch.visible = on and abandoned)


func _room_light(on: bool) -> void:
	room_lit = on
	_light_room()


## The ceiling lamp comes up with the relays, then the lamp over the dais.
func _light_room() -> void:
	var ceiling := room_lit and awake > 0.45
	for light: Light3D in room.find_children("*", "Light3D", true, false): light.visible = ceiling
	for lamp: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
		lamp.visible = ceiling
	rail_glow.visible = ceiling
	task.visible = room_lit and awake > 0.75
	bulb.emission_energy_multiplier = 3.0 if task.visible else 0.0


func _come_online() -> void:
	_abandon(false)
	awake = 0.0
	_power(false)
	_light_room()


## The lamp over the dais, the paint walked off between the door, the port and the machine, the chair and the masks.
func _furnish() -> void:
	for light: Light3D in room.find_children("*", "Light3D", true, false):
		light.light_energy = CEILING_DIM
		light.light_specular = 0.0
	for lamp: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
		lamp.material_override.albedo_color = Color.BLACK
		lamp.material_override.emission_energy_multiplier = 0.12
	var kit := FITTINGS.instantiate()
	add_child(kit)
	(kit.get_node("Chair") as Node3D).transform = Transform3D(Basis(Vector3.UP, deg_to_rad(152.0)), CHAIR_MOUNT)
	(kit.get_node("LampShade") as Node3D).position = LAMP_MOUNT
	(kit.get_node("LampBulb") as Node3D).position = LAMP_MOUNT
	bulb = _own_material(kit.get_node("LampBulb"))
	var rail: Node3D = kit.get_node("MaskRail")
	rail.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), RAIL_MOUNT)
	_solid(self, CHAIR_MOUNT + Vector3(0, 0.42, 0), Vector3(0.45, 0.84, 0.45))
	task = SpotLight3D.new()
	task.light_color = Color("ffe2b0")
	task.light_energy = TASK_LIGHT
	task.spot_range = 5.0
	task.spot_angle = 24.0
	task.spot_angle_attenuation = 0.7
	task.shadow_enabled = true
	task.rotation.x = -PI * 0.5
	task.position = LAMP_MOUNT - Vector3(0, 0.05, 0)
	add_child(task)
	# What the ceiling lamp still throws on the rail.
	rail_glow = OmniLight3D.new()
	rail_glow.light_color = Color("c9cdb0")
	rail_glow.light_energy = 0.4
	rail_glow.light_specular = 0.2
	rail_glow.omni_range = 2.6
	rail_glow.position = Vector3(-1.5, 2.3, 1.1)
	add_child(rail_glow)
	var stand := WALL_MOUNT + MachineWall.STAND
	_wear(ROOM, 0.005, PackedVector2Array([Vector2(0, 3), Vector2(-0.35, 1.2), Vector2(-1.6, -0.6), Vector2(-0.6, -0.5), Vector2(0, -0.6),
		Vector2(0.1, 1.0), Vector2(0, 3)]))
	_wear(Vector2(1.9, 0.86), stand.y + 0.004, PackedVector2Array([Vector2(0, 0.6), Vector2.ZERO]), Vector2(0, stand.z))
	for i in HOOKS - 1: # The last hook is free.
		var mask: Node3D = MASK.instantiate()
		add_child(mask)
		masks.append(mask)
	_hang_masks(true)


## A dead station's masks have dropped off their hooks, all but a few.
func _hang_masks(hung: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var rail := Transform3D(Basis(Vector3.UP, PI * 0.5), RAIL_MOUNT)
	for i in masks.size():
		var x := ((HOOKS - 1) * 0.5 - i) * HOOK_PITCH
		var spot := rail * Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.06, 0.06)), Vector3(x, 0, 0) + MASK_DROP)
		if not hung and i % 3 != 1:
			var basis := Basis(Vector3.UP, rng.randf_range(-PI, PI)) * Basis(Vector3.RIGHT, -PI * rng.randf_range(0.36, 0.5))
			spot = Transform3D(basis, Vector3(RAIL_MOUNT.x + rng.randf_range(0.2, 0.75), 0.085, spot.origin.z + rng.randf_range(-0.12, 0.12)))
		masks[i].transform = spot


func _wear(size: Vector2, height: float, path: PackedVector2Array, middle := Vector2.ZERO) -> void:
	var sheet := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	sheet.mesh = plane
	var worn := ShaderMaterial.new()
	worn.shader = WEAR
	var points := path.duplicate()
	points.resize(8)
	worn.set_shader_parameter("path", points)
	worn.set_shader_parameter("points", path.size())
	worn.set_shader_parameter("hollows", 0.0 if size == ROOM else 1.0)
	sheet.material_override = worn
	sheet.position = Vector3(middle.x, height, middle.y)
	add_child(sheet)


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
	awake = 0.0 if on else 1.0
	speaking = false
	wall.restore(on)
	_hang_masks(not on)
	_lay_tube()
	_power(not on)
	_light_room()
	torch.visible = on and torch_wanted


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
	wall.show_at(clock, awake, speaking, _voice)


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
	if site: await site.capture(camera, _save)
	elif rv: await _capture_cab(camera)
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
	var up := eye + MachineWall.STAND.y
	torch.reparent(camera, false)
	# name, eye position, target, seconds into the speech or -1, abandoned
	for shot: Array in [
		["entry", Vector3(0, eye, 2.75), Vector3(0, 1.55, -2.2), -1.0, false],
		["approach", Vector3(-0.35, eye, 0.9), Vector3(0.05, 1.8, -2.0), -1.0, false],
		["standing", Vector3(0, up, -1.0), Vector3(0, 1.95, -2.0), -1.0, false],
		["standing_up", Vector3(0, up, -1.1), Vector3(0, 2.75, -1.8), -1.0, false],
		["wing", Vector3(-0.1, up, -1.0), Vector3(1.2, 1.7, -1.5), -1.0, false],
		["speaking", Vector3(-0.3, eye, 0.75), Vector3(0.05, 1.8, -2.0), PHRASE * 0.4, false],
		["leaving", Vector3(0.9, eye, -0.7), Vector3(-1.9, 1.35, 1.7), -1.0, false],
		["masks", Vector3(-1.3, eye, 0.9), RAIL_MOUNT + Vector3(0, -0.1, 0.3), -1.0, false],
		["chair", Vector3(-0.8, eye, 1.2), Vector3(1.9, 0.9, -0.4), -1.0, false],
		["dead_entry", Vector3(0, eye, 2.3), Vector3(0, 1.7, -2.2), -1.0, true],
		["dead_masks", Vector3(0.9, eye, -0.3), Vector3(-2.2, 1.0, 1.0), -1.0, true],
	]:
		if shot[4] != abandoned: _abandon(shot[4])
		_aim(camera, shot[1], shot[2])
		speaking = shot[3] >= 0.0
		clock = maxf(shot[3], 0.0)
		_advance(0.0)
		for i in 20: await get_tree().process_frame
		await _save(shot[0])
	# The station comes up, then the whole announcement and the return to the status page.
	_aim(camera, Vector3(-0.2, eye, 1.3), Vector3(0, 1.75, -2.0))
	_come_online()
	torch.visible = false
	for frame in 30:
		await _save("online_%02d" % frame)
		_advance(0.15)
	_speak()
	for frame in 44:
		await _save("speech_%02d" % frame)
		_advance(0.15)
	await _capture_beacon(camera, eye)
	await _capture_delivery(camera, eye)


func _capture_beacon(camera: Camera3D, eye: float) -> void:
	_room_light(true)
	var box := BEACON_MOUNT
	# name, eye position, target, abandoned, flashlight, seconds after the tick
	for shot: Array in [
		["beacon_online", Vector3(1.5, eye, 0.9), box, false, false, 0.0],
		["beacon_flash", Vector3(1.4, eye, 0.7), box, true, false, 0.2],
		["beacon_between", Vector3(1.4, eye, 0.7), box, true, false, 1.2],
		["beacon_torch", Vector3(1.7, eye, 1.1), box, true, true, 1.2],
		["beacon_close", Vector3(2.3, eye - 0.05, 1.62), box + Vector3(0, 0.03, 0), true, true, 0.2],
		["beacon_doorway", Vector3(0, eye, 2.75), Vector3(1.4, 1.4, -0.4), true, false, 0.2],
		["beacon_from_dais", Vector3(0, eye + 0.15, -0.9), Vector3(1.2, 1.3, 2.4), true, false, 0.2],
	]:
		if shot[3] != abandoned: _abandon(shot[3])
		torch.visible = shot[4]
		_aim(camera, shot[1], shot[2])
		beacon.elapsed = BeaconBox.TICK * 2.0 + shot[5]
		_advance(0.0)
		for i in 30: await get_tree().process_frame
		await _save(shot[0])
	# Walking in, then turning toward the ticking.
	torch.visible = false
	beacon.elapsed = 0.0
	for frame in 90:
		var time := frame * 0.075
		var walk := smoothstep(0.0, 2.8, time)
		var turn := smoothstep(2.6, 4.4, time)
		var from := Vector3(0, eye, 2.75).lerp(Vector3(0.9, eye, 0.5), walk)
		_aim(camera, from, from + Vector3.FORWARD.rotated(Vector3.UP, lerpf(-0.35, -PI + 0.75, turn)) * 2.0 - Vector3(0, 0.1 * turn, 0))
		await _save("beacon_%03d" % frame)
		_advance(0.075)
	_abandon(false)


func _capture_delivery(camera: Camera3D, eye: float) -> void:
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
