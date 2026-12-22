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

const ROOM := Vector2(6, 6)
const SPEECH := ["delivery received .", "commendation four eight one two .", "new demands on file ."]
const SUPPLIES := preload("res://core/dispatch/dispatch_profile.tres")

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

var station: DispatchRoom
var goods := "battery"
var torch: SpotLight3D ## Stands in for the player's flashlight in the dark station.
var torch_wanted := true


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
	else: station.advance(delta)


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
	tube.page.free() # The room brings its own screen.
	tube.free()
	environment = BunkerLighting.create_environment()
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var adaptation := NightVisionEffect.new()
	adaptation.profile = PoiInterior.DARK_ADAPTATION_PROFILE
	add_child(adaptation)
	var room: PoiRoom = preload("res://world/poi_kit/rooms/megashelter/dispatch.tscn").instantiate()
	add_child(room)
	MegashelterInteriorLighting.apply(room, null, false)
	station = DispatchRoom.furnish(room, "--mirror" in OS.get_cmdline_user_args())
	station.set_process(false)
	station.status = {"code": "K7", "state": "ONLINE", "need": [["ENGINE REPAIR", ""], ["KIT", "x2"]], "quota": "2D 14:20"}
	station.refresh()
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
		station.tube.press(station.device.get_node("RepeatButton"), 0.008)
		_speak())
	controls.toggle("Powered", true, _power_room)
	controls.toggle("Room light", true, station.light)
	controls.button("Station comes online", _come_online)
	controls.button("Battery into the socket", func(): station.charge())
	controls.section("Pneumatic delivery")
	var names := PackedStringArray()
	for recipe in SUPPLIES.demand_recipes: names.append(RecipeCatalog.find(recipe).display_name)
	controls.choice("Goods", names, SUPPLIES.demand_recipes.find(goods), func(index: int): _load(SUPPLIES.demand_recipes[index]))
	controls.button("Send a delivery", func(): station.delivery = 0.0)
	controls.toggle("Abandoned station", false, _abandon)
	controls.toggle("Flashlight in the dark", true, func(on: bool):
		torch_wanted = on
		torch.visible = on and station.abandoned)


func _power_room(on: bool) -> void:
	station.tube.power(on)
	station.advance(0.0)


func _come_online() -> void:
	station.come_online()
	torch.visible = false


func _abandon(on: bool) -> void:
	station.abandon(on)
	torch.visible = on and torch_wanted


func _load(recipe: String) -> void:
	goods = recipe
	station.load_goods(load(RecipeCatalog.find(recipe).scene_path))


func _speak() -> void:
	station.speak(SPEECH)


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
	var rail := Vector3(-ROOM.x * 0.5 + DispatchRoom.WALL, 1.79, 0.95)
	# name, eye position, target, seconds into the speech or -1, abandoned
	for shot: Array in [
		["entry", Vector3(0, eye, 2.75), Vector3(0, 1.55, -2.2), -1.0, false],
		["approach", Vector3(-0.35, eye, 0.9), Vector3(0.05, 1.8, -2.0), -1.0, false],
		["standing", Vector3(0, up, -1.0), Vector3(0, 1.95, -2.0), -1.0, false],
		["standing_up", Vector3(0, up, -1.1), Vector3(0, 2.75, -1.8), -1.0, false],
		["wing", Vector3(-0.1, up, -1.0), Vector3(1.2, 1.7, -1.5), -1.0, false],
		["speaking", Vector3(-0.3, eye, 0.75), Vector3(0.05, 1.8, -2.0), 0.7, false],
		["leaving", Vector3(0.9, eye, -0.7), Vector3(-1.9, 1.35, 1.7), -1.0, false],
		["socket", Vector3(0.9, eye, 0.6), Vector3(2.5, 1.15, 1.1), -1.0, false],
		["masks", Vector3(-1.3, eye, 0.9), rail + Vector3(0, -0.1, 0.3), -1.0, false],
		["chair", Vector3(-0.8, eye, 1.2), Vector3(1.9, 0.9, -0.4), -1.0, false],
		["dead_entry", Vector3(0, eye, 2.3), Vector3(0, 1.7, -2.2), -1.0, true],
		["dead_socket", Vector3(0.9, eye, 0.6), Vector3(2.5, 1.15, 1.1), -1.0, true],
		["dead_masks", Vector3(0.9, eye, -0.3), Vector3(-2.2, 1.0, 1.0), -1.0, true],
	]:
		if shot[4] != station.abandoned: _abandon(shot[4])
		_aim(camera, shot[1], shot[2])
		if shot[3] >= 0.0: _speak()
		station.speaking = shot[3] >= 0.0
		station.clock = maxf(shot[3], 0.0)
		_advance(0.0)
		for i in 20: await get_tree().process_frame
		await _save(shot[0])
	if "--stills" in OS.get_cmdline_user_args():
		await _capture_delivery(camera, eye)
		return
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
	station.light(true)
	var box := station.beacon.position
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
		if shot[3] != station.abandoned: _abandon(shot[3])
		torch.visible = shot[4]
		_aim(camera, shot[1], shot[2])
		station.beacon.elapsed = BeaconBox.TICK * 2.0 + shot[5]
		_advance(0.0)
		for i in 30: await get_tree().process_frame
		await _save(shot[0])
	# Walking in, then turning toward the ticking.
	torch.visible = false
	station.beacon.elapsed = 0.0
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
	_power_room(true)
	station.light(true)
	var port_at := station.port.position
	var door_at := station.door.position
	var glow_at := DispatchRoom.LAUNCH + DispatchRoom.FLIGHT + DispatchRoom.SILENCE + DispatchRoom.LIGHT_HOLD * 0.5
	# name, eye position, target, seconds into the delivery, abandoned, goods
	for shot: Array in [
		["port", Vector3(-0.7, eye, -0.5), port_at + Vector3(0.4, 1.15, 0), -1.0, false],
		["port_open", Vector3(-0.6, eye, -1.5), port_at + Vector3(0.5, 1.05, 0), (DispatchRoom.OPENED + DispatchRoom.CLOSING) * 0.5, false, "battery"],
		["port_gasoline", Vector3(-0.6, eye, -1.5), port_at + Vector3(0.5, 1.05, 0), (DispatchRoom.OPENED + DispatchRoom.CLOSING) * 0.5, false, "gasoline"],
		["tube_west", Vector3(1.0, eye, -0.9), Vector3(-2.3, 2.3, 0.3), DispatchRoom.LAUNCH + 0.15, false],
		["tube_battery", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), DispatchRoom.LAUNCH + DispatchRoom.FLIGHT * 0.53, false, "battery"],
		["tube_gasoline", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), DispatchRoom.LAUNCH + DispatchRoom.FLIGHT * 0.53, false, "gasoline"],
		["tube_bandage", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), DispatchRoom.LAUNCH + DispatchRoom.FLIGHT * 0.53, false, "bandage"],
		["tube_repair_kit", Vector3(0.0, eye, 0.2), Vector3(-0.1, 3.1, 1.8), DispatchRoom.LAUNCH + DispatchRoom.FLIGHT * 0.53, false, "engine_repair_kit"],
		["door", Vector3(-0.6, eye, -0.3), Vector3(2.7, 1.6, -0.2), -1.0, false],
		["door_plate", Vector3(1.3, eye, -0.75), door_at + Vector3(0, 1.5, 0), -1.0, false],
		["door_lit", Vector3(-0.6, eye, -0.3), Vector3(2.7, 1.6, -0.2), glow_at, false],
		["room_corner", Vector3(2.0, eye, 2.1), Vector3(-1.4, 1.7, -1.4), -1.0, false],
		["room_entry", Vector3(0.0, eye, 2.5), Vector3(0.0, 1.6, -1.0), -1.0, false],
		["abandoned_tube", Vector3(0.5, eye, 0.1), Vector3(0.0, 2.95, 1.8), -1.0, true],
		["abandoned_door", Vector3(-0.6, eye, 0.3), Vector3(2.7, 1.5, -0.2), -1.0, true],
	]:
		if shot[4] != station.abandoned: _abandon(shot[4])
		if shot.size() > 5 and shot[5] != goods: _load(shot[5])
		_aim(camera, shot[1], shot[2])
		station.delivery = shot[3]
		_advance(0.0)
		for i in 20: await get_tree().process_frame
		await _save(shot[0])
	_abandon(false)
	_load("battery")
	if "--stills" in OS.get_cmdline_user_args(): return
	# The whole delivery, with the eye following the goods and then resting on the door.
	station.delivery = 0.0
	var look := port_at + Vector3(0.5, 1.2, 0)
	var frame := 0
	while station.delivery >= 0.0:
		var target := look
		if station.delivery > DispatchRoom.LAUNCH: target = station.run.at(clampf((station.delivery - DispatchRoom.LAUNCH) / DispatchRoom.FLIGHT, 0.0, 1.0) * station.run.length).origin
		if station.delivery > DispatchRoom.LAUNCH + DispatchRoom.FLIGHT: target = Vector3(2.7, 1.6, -0.3)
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
