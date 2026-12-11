extends RefCounted

const SCRAP := "res://props/scrap.tscn"
const CORPSE := "res://props/corpse.tscn"
const DEVICE := "res://equipment/item_box.tscn"
const BODY_RECIPE := "printed_player"

var recycler: Node
var feed_index := 0
var revival_started := false

## Shots pick their staging and F3 action by `setup`, not by shot id.
func _setup(world) -> String:
	return str(world.shot.get("setup", ""))

func prepare(world) -> bool:
	var rv: Chassis = world.rv
	if not rv.interior_requested.cabin: rv.toggle_interior_light("cabin")
	match _setup(world):
		"recycler":
			recycler = rv.get_node("Scrapper")
			var container := WorldEntities.get_container(world)
			for prop in [{"path": SCRAP, "mark": Vector3(0.5, 0.75, -0.8)},
				{"path": RoadSpawns.OIL_BARREL_SCENE, "mark": Vector3(-0.75, 1.0, -2.0)},
				{"path": CORPSE, "mark": Vector3(-0.55, 1.1, -4.1)}]:
				var item: Item = world.spawn(prop.path, rv.to_global(prop.mark), container, true)
				if item is CorpseProp:
					# An already injured survivor fits the hopper at full scale.
					item.kind = "player"
					item.item_name = "Player remains"
					for part in [&"left_arm", &"right_arm"]: item.body_state.sever(part)
			world.actor.global_position = rv.to_global(Vector3(-0.05, 0.55, 0.2))
			world._aim_at(recycler.global_position + Vector3.UP * 0.55)
		"station":
			world.station = rv.get_node("CraftingStation")
			for id in world.shot.recipes:
				var recipe := RecipeCatalog.find(id)
				for material in recipe.costs: rv.add_item(material, int(recipe.costs[material]) * 3)
			world._aim_at(world.station.spawn_marker.global_position + Vector3.UP * 0.22)
		"revival":
			world.station = rv.get_node("CraftingStation")
			rv.deposit_materials(RecipeCatalog.find(BODY_RECIPE).costs)
			world.actor.global_position = rv.to_global(Vector3(0.44, 0.52, 2.65))
			world._aim_at(world.station.to_global(Vector3(0, 1.06, 0)))
			var work_light := SpotLight3D.new()
			work_light.position = Vector3(0.62, 1.83, 0.12)
			work_light.light_color = Color(1, 0.89, 0.74)
			work_light.light_energy = 2.5
			work_light.spot_range = 3.6
			work_light.spot_angle = 50.0
			world.station.add_child(work_light)
			work_light.look_at(world.station.to_global(Vector3(0, 1.2, 0)))
		"repairs":
			var slots: RVStructureSlots = rv.get_node("StructureSlots")
			mark_panel(slots.panel("roof_0"), false)
			mark_panel(slots.panel("right_2"), true)
			rv.add_item("Metal Parts", (slots.panel("roof_0").definition.repair_cost + slots.panel("right_2").definition.rebuild_cost) * 3)
			var device: Item = world.spawn(DEVICE, rv.to_global(Vector3(0.8, 0.78, 0.2)), WorldEntities.get_container(world), true)
			device.pickup(world.actor)
			world._aim_at(rv.to_global(Vector3(0.55, 0.48, -0.8)))
	return true

func mark_panel(panel: RVStructurePanel, destroyed: bool) -> void:
	panel.set_health(0.0 if destroyed else panel.max_health * 0.35)

func trigger(world) -> bool:
	if _setup(world) == "revival":
		if revival_started or world.actor.is_player_dead or world.actor.invulnerable: return false
		if not world.station.craft_rejection_reason(BODY_RECIPE).is_empty(): return false
		revival_started = true
		world.actor.kill()
		_frame_revival_print(world)
		return true
	if _setup(world) == "recycler":
		while feed_index < world.staged.size():
			var item = world.staged[feed_index]
			if not is_instance_valid(item) or item.processing_owner == recycler:
				feed_index += 1
				continue
			if not recycler.props_being_crushed.is_empty(): return false
			if not item.freeze: return false
			if item is CorpseProp:
				if not item.initialized: return false
				item.set_processing(true)
				var pelvis: PhysicalBone3D = item.bodies["pelvis"]
				var head: PhysicalBone3D = item.bodies["head"]
				var spine := (head.global_position - pelvis.global_position).normalized()
				if spine.length_squared() > 0.5:
					item.global_basis = Basis(Quaternion(spine, Vector3.UP)) * item.global_basis
				item.global_position = recycler.to_global(Vector3(0, 1.40, 0))
				item.reset_physics_interpolation()
				recycler.recycle_prop(item)
				return item.processing_owner == recycler
			item.freeze = false
			item.global_position = recycler.to_global(Vector3(0, 0.95, 0))
			item.linear_velocity = Vector3.ZERO
			item.reset_physics_interpolation()
			return true
		return false
	var tablet: Node = world.rv.get_node("TabletScreen")
	if world.actor.in_ui_mode: return false
	tablet.interact_hold(world.actor)
	if not tablet.is_management_active(): return false
	if _setup(world) == "station":
		tablet.ui_instance.select_recipe(world.shot.recipes[0])
		tablet.ui_instance.select_page("crafting")
	else:
		tablet.ui_instance.select_slot("roof_0")
		tablet.ui_instance.select_page("structure")
	return true

## Unattended take for Movie Maker. Returns how long to keep filming, or -1 after failing.
func autoplay(world) -> float:
	var tablet: Node = world.rv.get_node("TabletScreen")
	match _setup(world):
		"recycler":
			for index in world.staged.size():
				var input = world.staged[index]
				if not world.trigger_take():
					world._fail("Could not feed the scrapper")
					return -1.0
				for frame in 900:
					await world.get_tree().physics_frame
					if not is_instance_valid(input): break
				if is_instance_valid(input):
					world._fail("Scrapper did not finish " + input.item_name)
					return -1.0
				await world.get_tree().create_timer(0.45).timeout
			return 4.0
		"station":
			if not world.trigger_take():
				world._fail("Could not open the tablet")
				return -1.0
			await world.get_tree().create_timer(0.75).timeout
			tablet.ui_instance._craft()
			if world.station.jobs.is_empty():
				world._fail("Craft failed: " + world.station.last_error)
				return -1.0
			tablet._close_ui()
			return RecipeCatalog.find(world.shot.recipes[0]).duration + 1.5
		"revival":
			return await _record_revival(world)
		"repairs":
			if not world.trigger_take():
				world._fail("Could not open Structure")
				return -1.0
			var construction: RVStructureConstruction = world.rv.get_node("StructureSlots").construction
			await world.get_tree().create_timer(0.8).timeout
			for job in [["roof_0", "repair"], ["right_2", "rebuild"]]:
				tablet.ui_instance.select_slot(job[0])
				tablet.ui_instance._begin_structure(job[1])
				if not construction.is_building():
					world._fail(construction.last_message)
					return -1.0
				await world.get_tree().create_timer(float(construction.job.duration) + 0.2).timeout
				if construction.last_message != "Construction complete":
					world._fail(construction.last_message)
					return -1.0
			tablet._close_ui()
			world._aim_at(world.rv.to_global(Vector3(1.9, 1.7, 4.0)))
			return 4.0
	return -1.0

func _frame_revival_print(world) -> void:
	var recovery: CanvasLayer = world.actor.recovery
	while is_instance_valid(recovery) and recovery.player.is_player_dead and not is_instance_valid(recovery.observer):
		await world.get_tree().physics_frame
	if not is_instance_valid(recovery) or not is_instance_valid(recovery.observer): return
	var observer: Camera3D = recovery.observer
	var station: CraftingStation = world.station
	observer.global_position = station.to_global(Vector3(1.94, 1.53, 1.5))
	observer.look_at(station.to_global(Vector3(0, 1.10, 0)), station.global_basis.y)
	observer.fov = 54.0
	observer.reset_physics_interpolation()

	# Wait for the print to reach the torso before cutting in on the nozzle.
	while is_instance_valid(recovery) and is_instance_valid(recovery.observer) and station.print_visual.progress < 0.55:
		await world.get_tree().physics_frame
	if not is_instance_valid(recovery) or not is_instance_valid(recovery.observer): return
	observer.global_position = station.to_global(Vector3(1.52, 1.63, -0.69))
	observer.look_at(station.to_global(Vector3(0, 1.48, 0)), station.global_basis.y)
	observer.fov = 45.0
	observer.reset_physics_interpolation()
	world.director.mark("print_close")

func _record_revival(world) -> float:
	await world.get_tree().create_timer(0.8).timeout
	if not world.trigger_take():
		world._fail("Could not trigger print revival")
		return -1.0
	world.director.mark("death")
	var recovery: CanvasLayer = world.actor.recovery
	var print_duration := RecipeCatalog.find(BODY_RECIPE).duration
	var watch_marked := false
	for frame in ceili((print_duration + 5.0) * Engine.physics_ticks_per_second):
		await world.get_tree().physics_frame
		if not watch_marked and is_instance_valid(recovery.observer):
			world.director.mark("printing")
			watch_marked = true
		if not world.actor.is_player_dead:
			if watch_marked and recovery.waking_in_printed_body:
				world.director.mark("wake")
				return recovery.WAKE_SECONDS + 1.1
			break
	world._fail("Player did not wake in the printed body: " + world.station.last_error)
	return -1.0

func autoplay_error(world) -> String:
	if _setup(world) == "station" and not world.station.jobs.is_empty(): return "Print did not finish: " + world.station.last_error
	if _setup(world) == "recycler" and (not recycler.props_being_crushed.is_empty() or world.staged.any(func(item): return is_instance_valid(item))):
		return "Scrapper did not finish all three items"
	return ""
