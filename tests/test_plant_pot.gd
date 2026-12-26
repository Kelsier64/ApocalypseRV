extends SceneTree
## One plant from seed to harvest on the production RV: light, water, lapses, pickup and loot sources.
const POT := "res://equipment/plant_pot.tscn"
const HOUR := WorldClock.DAY_SECONDS / 24.0
const NOON := 12.0
const MIDNIGHT := 0.0
const SEED_TABLES := ["shed", "camp", "civilian_shelter"]

var failures: Array[String] = []
var world: Node3D
var clock: WorldClock
var rv: Chassis
var actor: CharacterBody3D
var pot: PlantPot
var needs: PlantPotDefinition

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

## Moves the clock in small steps while the hour of day stays put.
func pass_hours(hours: float, hour_of_day: float) -> void:
	var left := hours
	while left > 0.0:
		var step := minf(0.25, left)
		clock.elapsed_seconds = (clock.day_number() + 1) * WorldClock.DAY_SECONDS + hour_of_day * HOUR
		pot._settled = clock.elapsed_seconds
		clock.advance_game_seconds(step * HOUR, 0.0)
		left -= step

func hold(path: String) -> void:
	actor.inventory.items.clear()
	actor.inventory.active_slot = 0
	if path.is_empty(): return
	var item := (load(path) as PackedScene).instantiate() as Item
	var shown: String = item.definition.display_name if item.definition != null else item.item_name
	check(actor.add_item(shown, false, path), "Hold " + path)
	item.free()

func plant_new() -> void:
	pot.plant.merge({"planted": false, "growth": 0.0, "water": 0.0}, true)
	hold(needs.seed_scene.resource_path)
	pot.interact(actor)

func mount(at: Vector3) -> void:
	pot.confirm_placement(rv.global_transform * Transform3D(Basis.IDENTITY, at), rv, rv)
	pot.settle()

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	PlaygroundStage.flat_lot(world, Vector2(60, 60))
	clock = WorldClock.new()
	clock.name = "WorldClock"
	world.add_child(clock)
	clock.running = false
	clock.weather_running = false
	clock.weather.set_weather(Vector3(1, 0, 0), true)
	rv = PlaygroundStage.parked_rv(world)
	actor = PlaygroundStage.player(world, Vector3(6, 0.05, 0))
	for i in Engine.physics_ticks_per_second: await physics_frame
	pot = (load(POT) as PackedScene).instantiate() as PlantPot
	rv.add_child(pot)
	needs = pot.definition
	# The side wall's windows end well above the floor; the middle of the aisle is out of their reach.
	var by_window := Vector3(1.5, 0.5, 0.0)
	var aisle := Vector3(0.0, 0.5, 0.0)
	mount(by_window)
	await physics_frame
	check(pot.can_operate(), "The pot works once mounted in the RV")
	rv.interior_requested.cabin = false
	for i in 3: await physics_frame

	check_planting()
	check_growth(by_window, aisle)
	await check_lamp(aisle)
	mount(by_window)
	check_lapse()
	check_harvest()
	check_rain()
	check_pickup(by_window)
	check_sources()

	if failures.is_empty(): print("PASS: plant pot")
	quit(0 if failures.is_empty() else 1)

func check_planting() -> void:
	hold("")
	check(pot.interact(actor) == "Needs seeds" and not pot.plant.planted, "An empty hand plants nothing")
	hold(needs.seed_scene.resource_path)
	check(pot.interaction_hint(actor) == "Plant seeds", "The control guide offers planting with seeds in hand")
	var guide := {}
	actor.interaction._add_target_hints(pot, guide, true)
	check(guide.get("E") == "Plant seeds" and guide.has("F"), "The J guide shows planting and detaching: " + str(guide))
	actor.interaction._invoke(pot, "interact")
	check(actor.interaction._recovery_message == "Seeds planted", "The action panel answers E on the pot")
	check(pot.plant.planted and actor.inventory.items.is_empty(), "Planting uses up the seeds")
	check(pot._shown == "Sprout", "A new plant is a sprout in damp soil, not " + pot._shown)

func check_growth(by_window: Vector3, aisle: Vector3) -> void:
	pass_hours(needs.growth_hours * 0.5, NOON)
	check(is_equal_approx(pot.plant.growth, 0.5), "Daylight at a window and damp soil grow the plant by the hour, got %.3f" % pot.plant.growth)
	check(pot._shown == "Young", "Half way it stands as a young plant")
	var before: float = pot.plant.growth
	pass_hours(2.0, MIDNIGHT)
	check(pot.plant.growth == before, "Nothing grows at night without a lamp")
	mount(aisle)
	pass_hours(2.0, NOON)
	check(pot.plant.growth == before, "Daylight does not reach the middle of the cabin")
	mount(by_window)

	# Coarse and fine steps over the same hours must agree.
	var results: Array[float] = []
	for step: float in [0.02, 1.0]:
		pot.plant.merge({"growth": 0.0, "water": needs.water_hours}, true)
		clock.elapsed_seconds = 10.0 * WorldClock.DAY_SECONDS + 9.0 * HOUR
		pot._settled = clock.elapsed_seconds
		for i in roundi(4.0 / step): clock.advance_game_seconds(step * HOUR, 0.0)
		results.append(pot.plant.growth)
	check(absf(results[0] - results[1]) < 0.001 and results[0] > 0.0, "Growth follows game time, not the number of steps: " + str(results))

func check_lamp(aisle: Vector3) -> void:
	mount(aisle)
	var strip: Item
	for device in rv.get_equipment():
		if device is CabinLightStrip and (strip == null or device.position.length() < strip.position.length()): strip = device
	check(strip != null, "The production RV carries a cabin light strip")
	if strip == null: return
	mount(Vector3(strip.position.x, aisle.y, strip.position.z))
	plant_new()
	rv.interior_requested.cabin = true
	for i in 5: await physics_frame
	pass_hours(1.0, MIDNIGHT)
	check(pot.plant.growth > 0.0, "A lit cabin lamp grows the plant at night")
	var before: float = pot.plant.growth
	rv.interior_requested.cabin = false
	for i in 5: await physics_frame
	pass_hours(1.0, MIDNIGHT)
	check(pot.plant.growth == before, "Switching the lamp off stops it")

func check_lapse() -> void:
	plant_new()
	pass_hours(needs.growth_hours * 0.4, NOON)
	pot.plant.water = 1.0
	var before: float = pot.plant.growth
	pass_hours(1.0 + needs.water_hours * 2.0, NOON)
	check(is_equal_approx(pot.plant.growth, before + 1.0 / needs.growth_hours), "Growth stops when the soil runs dry")
	check(pot.is_dry() and pot._shown == "YoungDry", "A dry plant droops")
	hold("")
	pot.interact(actor)
	check(pot.is_dry(), "Bare hands do not water it")
	for scene in needs.water_scenes:
		pot.plant.water = 0.0
		hold(scene.resource_path)
		pot.interact(actor)
		check(pot.plant.water == needs.water_hours and actor.inventory.items.size() == 1, "Waters the plant and stays in hand: " + scene.resource_path)
	check(pot._shown == "Young", "Watered, it stands up again")
	before = pot.plant.growth
	pass_hours(1.0, NOON)
	check(pot.plant.growth > before, "Growth picks up where it stopped")

func check_harvest() -> void:
	plant_new()
	pot.plant.water = needs.growth_hours * 2.0
	pass_hours(needs.growth_hours + 0.5, NOON)
	check(pot.is_ripe() and pot._shown == "Ripe", "The plant ripens after its growth hours")
	hold("")
	for i in PlayerInventory.MAX_SLOTS - 1: actor.add_item("Bandage", false, "res://props/medical/bandage.tscn")
	pot.interact(actor)
	check(pot.is_ripe() and actor.inventory.items.size() == PlayerInventory.MAX_SLOTS - 1, "Without room for both the harvest waits on the plant")
	hold("")
	pot.interact(actor)
	var got: Array = actor.inventory.items.map(func(entry: Dictionary) -> String: return entry.scene_path)
	check(got == [needs.crop_scene.resource_path, needs.seed_scene.resource_path], "A harvest gives one food and one packet of seeds: " + str(got))
	check(not pot.plant.planted and pot._look == null, "The pot is empty after the harvest")
	check(FoodCatalog.definition_for(needs.crop_scene.resource_path) != null, "The crop can be eaten")

func check_rain() -> void:
	plant_new()
	pot.plant.water = 0.0
	clock.weather.set_weather(Vector3(0, 1, 0), true)
	pass_hours(0.25, NOON)
	check(pot.is_dry(), "The roof keeps rain off a pot in the cabin")
	mount(Vector3(0, 2.8, 0))
	pass_hours(0.25, NOON)
	check(not pot.is_dry() and pot.plant.lit, "Rain waters a pot under the open sky")
	clock.weather.set_weather(Vector3(1, 0, 0), true)

func check_pickup(by_window: Vector3) -> void:
	mount(by_window)
	plant_new()
	pass_hours(needs.growth_hours * 0.5, NOON)
	var growth: float = pot.plant.growth
	hold("")
	check(actor.add_prop_item(pot, POT), "A planted pot can be carried")
	pot.free()
	var record: Dictionary = actor.inventory.active_item()
	check(ItemState.valid(POT, record.state) and record.state.service.is_empty(), "The plant stays out of the checkpoint format")
	var next := (load(POT) as PackedScene).instantiate() as PlantPot
	next.restore_item_state(record.state)
	rv.add_child(next)
	pot = next
	check(pot.plant.planted and pot.plant.growth == growth and pot._shown == "Young", "Its plant is still there when it is put down")
	mount(by_window)
	pass_hours(1.0, NOON)
	check(pot.plant.growth > growth, "It grows on after moving")
	var fresh := (load(POT) as PackedScene).instantiate() as PlantPot
	world.add_child(fresh)
	check(not fresh.plant.planted, "Another pot starts empty")
	fresh.free()

func check_sources() -> void:
	for id: String in SEED_TABLES:
		var table := load("res://world/loot_tables/%s.tres" % id) as LootTable
		check(needs.seed_scene in table.uncommon and table.uncommon.count(needs.seed_scene) == 1, "Seeds are an uncommon find in " + id)
	for path in [needs.seed_scene.resource_path, needs.crop_scene.resource_path, POT]:
		check(SaveSceneCatalog.resolve(path, "item") != null, "Registered: " + path)
	check(RecipeCatalog.find("plant_pot").scene_path == POT, "The pot is crafted")
