extends Node3D

const SCENARIOS := ["Treatment", "Food", "Lighting", "Field repair", "Salvage", "Recycler intake", "Plant pot", "Charging dock"]
const APPARITION := preload("res://enemies/black_apparition/black_apparition.tscn")
const LIGHTS := ["Road Flare", "Chemical Lightstick", "Flashlight"]
const MEDICINE := [
	"res://props/medical/bandage.tscn",
	"res://props/medical/painkillers.tscn",
	"res://props/medical/first_aid_kit.tscn",
]
const FOOD := [
	"res://props/food/instant_coffee.tscn",
	"res://props/food/canned_peaches.tscn",
	"res://props/food/military_ration.tscn",
]
const SALVAGE := [
	"corroded_car_battery", "alternator", "seat_cushion", "cracked_headlight", "bald_tire",
	"extension_cord", "cleaning_supplies_jug", "propane_tank", "field_telephone", "empty_ammo_crate",
	"gas_mask", "military_radio_pack", "pharmacy_bottles", "cash_register",
	"plastic_water_drum", "circuit_board_rack", "vending_machine_core",
]

## On the cabin floor beside the side door, in chassis space.
const PLANT_POT := Vector3(1.5, 0.5, 1.6)
## On the right wall behind the side door, in chassis space, turned as placement turns it.
const WALL_DOCK := Transform3D(Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK), Vector3(1.788, 1.45, 2.5))

var controls := PlaygroundControls.new()
var player: CharacterBody3D
var apparition: BlackApparition
var propane_target: Item

func _ready() -> void:
	get_window().title = "ApocalypseRV - Loot Expansion"
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	print("PLAYGROUND scenario=%s" % scenario)
	PlaygroundStage.flat_lot(self, Vector2(30, 30))
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	if scenario == "Field repair":
		await _setup_field_repair()
		return
	if scenario == "Salvage":
		await _setup_salvage()
		return
	if scenario == "Recycler intake":
		await _setup_recycler_intake()
		return
	if scenario == "Plant pot":
		await _setup_plant_pot()
		return
	if scenario == "Charging dock":
		await _setup_charging_dock()
		return
	player = PlaygroundStage.player(self, Vector3(0.0, 0.27, 0.0))
	if scenario == "Lighting":
		_setup_lighting()
		return

	player.survival.hunger = 34.0
	player.survival.san = 65.0
	player.current_player_health = 30.0 if scenario == "Treatment" else player.max_player_health
	player._update_health_bar()
	player._update_food_bar()
	player._update_san_bar()
	var paths := MEDICINE if scenario == "Treatment" else FOOD
	for index in paths.size():
		var definition: ItemDefinition
		if scenario == "Treatment": definition = PlayerConsumables.MEDICINE[paths[index]]
		else: definition = FoodCatalog.definition_for(paths[index])
		player.add_item(definition.display_name, false, paths[index])
	controls.note("Select supplies with 1–3. Hold right mouse to use. Sprint with Shift, or jump with Space, to interrupt a hold.")
	controls.readout("HP", func(): return "%.1f / %.0f" % [player.current_player_health, player.max_player_health])
	controls.readout("Stamina", func(): return "%.1f" % player.current_stamina)
	controls.readout("Food", func(): return "%.1f" % player.survival.hunger)
	controls.choice("Difficulty", Difficulty.names(), Difficulty.current,
		func(index: int): Difficulty.current = index as Difficulty.Level)
	controls.button("Take 10 damage", func(): player.take_damage(10.0))

func _setup_lighting() -> void:
	for child in get_children():
		if child is DirectionalLight3D:
			child.hide()
		elif child is WorldEnvironment:
			child.environment.background_color = Color(0.035, 0.047, 0.06)
			child.environment.ambient_light_energy = 0.12
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 2.5, 0.23)
	collision.shape = shape
	wall.add_child(collision)
	wall.position = Vector3(2.4, 1.25, -3.0)
	add_child(wall)
	RoadsideKit.part(wall, shape.size, Vector3.ZERO, Color(0.39, 0.41, 0.40))
	player.add_item(LIGHTS[0], false, DisposableLight.FLARE)
	player.add_item(LIGHTS[1], false, DisposableLight.LIGHTSTICK)
	player.add_item(LIGHTS[2], false, "res://props/flashlight.tscn")
	apparition = APPARITION.instantiate() as BlackApparition
	add_child(apparition)
	apparition.configure(player, true)
	controls.note("1–3 select lights, RMB activates, G drops, F places. A lit flare burns away when you put it back in the bag.")
	controls.readout("Held light", _held_light_readout)
	controls.readout("Black apparition", func(): return BlackApparition.Phase.keys()[apparition.phase].capitalize())
	controls.button("Spawn apparition nearby", _spawn_apparition)
	controls.button("Spawn apparition behind wall", func(): apparition.emerge(Vector3(3.2, 0.04, -4.0), player.camera))

func _spawn_apparition() -> void:
	var point := player.global_position + player.global_basis * Vector3(1.65, 0.0, -1.8)
	point.y = 0.04
	apparition.emerge(point, player.camera)

func _held_light_readout() -> String:
	var held := player.held_item_node as DisposableLight
	if held == null: return player.get_active_item_name()
	if not held.enabled: return held.item_name + " (unlit)"
	return "%s  %.1f s" % [held.item_name, held.condition * DisposableLight.burn_seconds(held.scene_file_path) / 100.0]

func _setup_field_repair() -> void:
	var rv := PlaygroundStage.parked_rv(self)
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var panel := rv.get_node("RightFront") as RVStructurePanel
	panel.set_health(panel.max_health * 0.45)
	rv.puncture_wheel(0)
	rv.set_engine_running(true)
	var socket := rv.get_node("WheelSocket0") as WheelHitbox
	var tire := (load(Chassis.WHEEL_PROP_SCENE) as PackedScene).instantiate() as Item
	tire.condition = 0.0
	tire.rotation.x = PI / 2.0
	tire.position = Vector3(5.2, Chassis.WHEEL_WIDTH * 0.6, -0.7)
	add_child(tire)
	player = PlaygroundStage.player(self, Vector3(4.2, 0.05, -4.0), PI / 2.0)
	player.add_item("Duct Tape", false, RepairOperation.DUCT_TAPE)
	for count in 2: player.add_item("Tire Patch Kit", false, RepairOperation.TIRE_PATCH_KIT)
	_aim_at_repair(panel.global_position)
	controls.note("Select a repair item and hold H on the matching panel or tire. The parked RV can idle during a repair.")
	controls.readout("Panel HP", func(): return "%.0f / %.0f" % [panel.current_health, panel.max_health])
	controls.readout("Mounted tire", func(): return "%.0f%%" % rv.wheel_health[0])
	controls.readout("Loose tire", func(): return "%.0f%%" % tire.condition if is_instance_valid(tire) else "Picked up")
	controls.readout("Engine", func(): return "Running" if rv.energy.engine_running else "Off")
	controls.buttons([
		["Aim at panel", func(): _aim_at_repair(panel.global_position)],
		["Aim at mounted tire", func(): _aim_at_repair(socket.global_position)],
		["Aim at loose tire", func():
			if is_instance_valid(tire): _aim_at_repair(tire.get_node("CollisionShape3D").global_position)],
	])
	controls.buttons([
		["Toggle engine", func(): rv.set_engine_running(not rv.energy.engine_running)],
		["Destroy panel", func(): panel.take_damage(panel.max_health)],
	])
	print("PLAYGROUND field repair ready")

func _aim_at_repair(point: Vector3) -> void:
	player.global_position = Vector3(point.x + 2.15, 0.05, point.z)
	player.velocity = Vector3.ZERO
	player.rotation.y = PI / 2.0
	player.camera.look_at(point)
	player.reset_physics_interpolation()

func _setup_plant_pot() -> void:
	# The clock drives this lot's sun and sky by node name.
	for child in get_children():
		if child is WorldEnvironment: child.name = "WorldEnvironment"
		elif child is DirectionalLight3D: child.name = "DirectionalLight3D"
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	add_child(clock)
	clock.set_time(1, 11.0)
	clock.weather.set_weather(Vector3(1, 0, 0), true)
	var rv := PlaygroundStage.parked_rv(self)
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var pot := (load("res://equipment/plant_pot.tscn") as PackedScene).instantiate() as PlantPot
	rv.add_child(pot)
	pot.confirm_placement(rv.global_transform * Transform3D(Basis.IDENTITY, PLANT_POT), rv, rv)
	var needs: PlantPotDefinition = pot.definition
	player = PlaygroundStage.player(self, rv.to_global(PLANT_POT + Vector3(-1.3, 0.05, 0.15)))
	player.camera.look_at(pot.to_global(PlantPot.PLANT_TOP))
	player.rotation.y = player.camera.global_rotation.y
	player.camera.rotation = Vector3(player.camera.rotation.x, 0, 0)
	player.add_item("Tomato Seeds", false, needs.seed_scene.resource_path)
	player.add_item("Enamel Kettle", false, needs.water_scenes[0].resource_path)
	var skip := func(hours: float) -> void:
		for step in roundi(hours * 6.0): clock.advance_game_seconds(600.0, 0.0)
	controls.note("Plant with the seeds, water with the kettle, harvest when ripe, all with E. Hold F to lift the pot and mount it elsewhere.")
	controls.readout("Growth", func(): return "%d%%" % roundi(pot.plant.growth * 100.0) if is_instance_valid(pot) else "Carried")
	controls.readout("Water", func(): return "%.1f h" % pot.plant.water if is_instance_valid(pot) else "Carried")
	controls.readout("Light", func(): return "Yes" if is_instance_valid(pot) and pot.plant.lit else "No")
	controls.buttons([
		["Skip 1 hour", skip.bind(1.0)],
		["Skip 6 hours", skip.bind(6.0)],
		["Dry the soil", func():
			if is_instance_valid(pot): pot.plant.water = 0.0
			skip.call(0.2)],
		["Toggle cabin lights", func(): rv.interior_requested.cabin = not rv.interior_requested.cabin],
		["Rain", func(): clock.weather.set_weather(Vector3(0, 2, 0), true)],
		["Clear", func(): clock.weather.set_weather(Vector3(1, 0, 0), true)],
	])
	print("PLAYGROUND plant pot ready")
	if "--capture" in OS.get_cmdline_user_args(): await _capture_plant_pot(pot, rv)

## Saves the ripe and the dry plant in the RV and the seeds in hand, then quits.
func _capture_plant_pot(pot: PlantPot, rv: Chassis) -> void:
	var folder := "res://.godot/loot-expansion-captures"
	DirAccess.make_dir_recursive_absolute(folder)
	var camera := Camera3D.new()
	camera.fov = 60.0
	add_child(camera)
	for state: Array in [["ripe", 1.0, 20.0], ["growing", 0.6, 20.0], ["dry", 0.6, 0.0], ["seed-in-hand", 0.0, 20.0]]:
		pot.plant.merge({"planted": state[1] > 0.0, "growth": state[1], "water": state[2]}, true)
		pot._show_plant()
		if state[0] == "seed-in-hand":
			player.camera.rotation.x = -0.2
			player.camera.make_current()
		else:
			camera.global_position = rv.to_global(PLANT_POT + Vector3(-1.15, 1.0, 0.55))
			camera.look_at(pot.to_global(Vector3(0, 0.28, 0)))
			camera.make_current()
		for frame in 40: await get_tree().physics_frame
		for frame in 2: await RenderingServer.frame_post_draw
		var path := folder.path_join("plant-pot-%s.png" % state[0])
		get_viewport().get_texture().get_image().save_png(path)
		print("CAPTURE: " + ProjectSettings.globalize_path(path))
	get_tree().quit()

func _setup_charging_dock() -> void:
	var rv := PlaygroundStage.parked_rv(self)
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var dock := (load("res://equipment/charging_dock.tscn") as PackedScene).instantiate() as ChargingDock
	rv.add_child(dock)
	dock.confirm_placement(rv.global_transform * WALL_DOCK, rv, rv.get_node("RightRear"))
	player = PlaygroundStage.player(self, rv.to_global(Vector3(0.75, 0.55, 2.5)))
	# Aim once the player stands on the cabin floor; the dock is a small target.
	for frame in 30: await get_tree().physics_frame
	var aim := dock.to_global(Vector3(0.03, 0.03, 0))
	player.camera.look_at(aim)
	player.rotation.y = player.camera.global_rotation.y
	player.camera.look_at(aim)
	for share: float in [0.2, 0.0]:
		player.add_item(ItemNames.FLASHLIGHT, false, "res://props/flashlight.tscn", {"flashlight": {"charge": Flashlight.FULL_CHARGE * share, "on": false}})
	controls.note("Aim at the dock. E lays the held flashlight in it and takes it back. Hold F to lift the dock and mount it on another wall, the floor or a table.")
	controls.readout("Dock", func(): return dock.readout() if is_instance_valid(dock) else "Carried")
	controls.readout("RV battery", func(): return "%.1f / %.0f" % [rv.current_power, rv.max_power])
	controls.buttons([
		["Charge 10 s", func():
			if is_instance_valid(dock): dock.step_work(10.0)],
		["Empty RV battery", func(): rv.energy.battery.charge = 0.0],
		["Fill RV battery", func(): rv.energy.battery.charge = rv.energy.battery.capacity],
	])
	print("PLAYGROUND charging dock ready")
	if "--capture" in OS.get_cmdline_user_args(): await _capture_charging_dock(dock)

## Saves the empty and the charging dock as the player sees them, a close view and the dock in hand, then quits.
func _capture_charging_dock(dock: ChargingDock) -> void:
	var folder := "res://.godot/loot-expansion-captures"
	DirAccess.make_dir_recursive_absolute(folder)
	var close := Camera3D.new()
	close.fov = 45.0
	add_child(close)
	close.global_position = dock.to_global(Vector3(0.05, 0.42, 0.42))
	close.look_at(dock.to_global(Vector3(0.0, 0.03, 0.0)))
	for shot: String in ["empty", "charging", "close", "in-hand"]:
		match shot:
			"charging": dock.interact(player)
			"close": close.make_current()
			"in-hand":
				player.add_item("Charging Dock", false, dock.scene_file_path)
				player.inventory.active_slot = player.inventory.item_count() - 1
				player._equip_active_slot()
				player.camera.rotation.x = -0.1
				player.camera.make_current()
		for frame in 40: await get_tree().physics_frame
		for frame in 2: await RenderingServer.frame_post_draw
		var path := folder.path_join("charging-dock-%s.png" % shot)
		get_viewport().get_texture().get_image().save_png(path)
		print("CAPTURE: " + ProjectSettings.globalize_path(path))
	get_tree().quit()

func _setup_salvage() -> void:
	var rv := PlaygroundStage.parked_rv(self, Vector3(-7.5, 1.6, 0))
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	for i in 2:
		var counter := StaticBody3D.new()
		counter.position = Vector3(0, .40, -.65 - 2.5 * i)
		var shape := BoxShape3D.new()
		shape.size = Vector3(6.9, .8, 1.0)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		counter.add_child(collision)
		add_child(counter)
		RoadsideKit.part(counter, shape.size, Vector3.ZERO, Color(.29, .33, .33))
	for i in SALVAGE.size():
		var scene := load("res://props/scavenge_loot/%s.tscn" % SALVAGE[i]) as PackedScene
		var floor := Vector3((i % 7 - 3) * .94, .8, -.65 - 2.5 * floori(i / 7.0))
		if i >= 14: floor = Vector3((i - 15) * 1.35, 0, -5.0)
		_salvage_item(scene, floor)
	player = PlaygroundStage.player(self, Vector3(0, .05, 2.4))
	player.add_item("Pistol", false, PistolRules.PISTOL_SCENE)
	player.add_item("Pistol Ammo", false, PistolRules.AMMO_SCENE)
	controls.note("Tap E to pick up salvage. Face the RV scrapper with an item selected and hold E to recycle it. The separate tank is for the pistol check.")
	controls.readout("Selected", func(): return player.get_active_item_name())
	controls.readout("Unrefined fuel", func(): return str(rv.get_item_count(ItemNames.UNREFINED_FUEL)))
	controls.readout("Electronic scrap", func(): return str(rv.get_item_count(ItemNames.ELECTRONIC_SCRAP)))
	controls.buttons([
		["Aim at test tank", _aim_at_propane],
		["Go to display", func():
			player.global_position = Vector3(0, .05, 2.4)
			player.rotation.y = 0
			player.camera.rotation.x = 0
			player.velocity = Vector3.ZERO
			player.reset_physics_interpolation()],
	])
	_spawn_propane_target()
	print("PLAYGROUND salvage ready")
	if "--capture" in OS.get_cmdline_user_args(): await _capture_salvage()

## Saves the front counter, the back counter and the large items on the floor, then quits.
func _capture_salvage() -> void:
	var folder := "res://.godot/loot-expansion-captures"
	DirAccess.make_dir_recursive_absolute(folder)
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var views := {
		"front-counter": [Vector3(0, 1.9, 1.95), Vector3(0, .85, -.65)],
		"back-counter": [Vector3(0, 2.3, -.4), Vector3(0, .85, -3.15)],
		"floor": [Vector3(0, 1.75, -3.0), Vector3(0, .45, -5.0)],
	}
	for view: String in views:
		camera.position = views[view][0]
		camera.look_at(views[view][1])
		for frame in 2: await RenderingServer.frame_post_draw
		var path := folder.path_join(view + ".png")
		get_viewport().get_texture().get_image().save_png(path)
		print("CAPTURE: " + ProjectSettings.globalize_path(path))
	get_tree().quit()

func _salvage_item(scene: PackedScene, floor: Vector3) -> Item:
	var item := scene.instantiate() as Item
	item.position = floor + Vector3.UP * (.015 - item.get_placement_bounds().position.y)
	add_child(item)
	return item

func _setup_recycler_intake() -> void:
	var rv := PlaygroundStage.parked_rv(self, Vector3(-7.5, 1.6, 0))
	for frame in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var recycler: Item = rv.get_node("Scrapper")
	# Give the hopper a clear overhead view while it still draws RV power.
	recycler.confirm_placement(Transform3D(Basis.IDENTITY, Vector3(0, .02, 0)), rv, rv)
	player = PlaygroundStage.player(self, Vector3(1.35, .05, 1.55))
	player.look_at(Vector3(0, player.global_position.y, 0))
	player.camera.look_at(recycler.to_global(Vector3(0, .98, 0)))
	player.reset_physics_interpolation()
	controls.note("Replay an off-center toss. The menu closes so you can watch from release to the rollers.")
	controls.buttons([
		["Toss scrap metal", _toss_into_recycler.bind(recycler, preload("res://props/scrap.tscn"), .29)],
		["Toss oil barrel", _toss_into_recycler.bind(recycler, preload("res://props/oil_barrel.tscn"), .14)],
		["Toss a batch", _toss_batch.bind(recycler)],
	])
	print("PLAYGROUND recycler intake ready")

func _toss_batch(recycler: Item) -> void:
	for i in recycler.queue_capacity + 2:
		var offset := -.18 if i % 2 == 0 else .18
		var depth := -.02 if i % 4 < 2 else .32
		_toss_into_recycler(recycler, preload("res://props/scrap.tscn"), offset, depth)
		await get_tree().create_timer(.14, false, true).timeout

func _toss_into_recycler(recycler: Item, scene: PackedScene, offset: float, depth := .27) -> void:
	player.close_settings()
	var input := scene.instantiate() as Item
	WorldEntities.get_container(self).add_child(input)
	var bounds: AABB = recycler.FEED.geometry_bounds(input)
	input.global_transform = recycler.global_transform * Transform3D(Basis.IDENTITY, Vector3(offset, 1.30 - bounds.position.y, depth))
	input.linear_velocity = recycler.global_basis * Vector3(0, -.4, -.75)
	input.reset_physics_interpolation()

func _spawn_propane_target() -> void:
	propane_target = _salvage_item(load(OilBarrel.PROPANE_TANK_SCENE), Vector3(8, 0, -4))

func _aim_at_propane() -> void:
	if not is_instance_valid(propane_target): _spawn_propane_target()
	player.global_position = propane_target.global_position + Vector3(0, -propane_target.global_position.y + .05, 4.0)
	player.rotation.y = 0
	player.velocity = Vector3.ZERO
	player.camera.look_at(propane_target.global_position)
	player.reset_physics_interpolation()
