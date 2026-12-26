extends Item
class_name PlantPot
## Grows one plant while mounted in an RV. Each clock minute settles the time since
## the last one, so growth follows game time, wherever the player is.

const PLANT := preload("res://assets/models/plant_pot/tomato_plant.glb")
const GLASS := preload("res://rv/visuals/glass.tres")
const YOUNG_FROM := 0.3
const PLANT_TOP := Vector3(0, 0.3, 0)
const SKY_RAY := 40.0
const DAYLIGHT := 0.5
const HOUR := 3600.0

var clock: WorldClock
## planted, growth (0 to 1), water (hours left), lit. Slot changes recreate this
## actor, so the owning run keeps it by item identity, outside the checkpoint.
var plant := {}
var _settled := 0.0
var _windows: Array[Node3D] = []
var _windows_rv: Node3D
var _windows_stale := true
var _shown := ""
var _look: Node3D

func _ready() -> void:
	super._ready()
	_load_plant()

func restore_item_state(state: Dictionary) -> void:
	super.restore_item_state(state)
	if is_inside_tree(): _load_plant()

func _load_plant() -> void:
	var domain := WorldActorSnapshot.domain(self)
	var plants: Dictionary = {}
	if domain != null:
		if not domain.has_meta("plants"): domain.set_meta("plants", {})
		plants = domain.get_meta("plants")
	plant = plants.get(persistent_id, {"planted": false, "growth": 0.0, "water": 0.0, "lit": false})
	# Fresh identities only enter the record once something grows in them.
	if not presentation_only: _follow_clock()
	_show_plant()

func _remember() -> void:
	var domain := WorldActorSnapshot.domain(self)
	if domain != null and domain.has_meta("plants"): domain.get_meta("plants")[persistent_id] = plant

func _follow_clock() -> void:
	var found := _find_clock()
	if found == clock: return
	if is_instance_valid(clock) and clock.minute_changed.is_connected(_on_minute): clock.minute_changed.disconnect(_on_minute)
	clock = found
	if clock == null: return
	clock.minute_changed.connect(_on_minute)
	_settled = clock.elapsed_seconds

func _find_clock() -> WorldClock:
	var node: Node = get_parent()
	while node != null:
		var candidate := node.get_node_or_null("WorldClock") as WorldClock
		if candidate != null: return candidate
		node = node.get_parent()
	return null

func _on_minute(_day: int, _hour: int, _minute: int) -> void:
	settle()

## Applies the time since the last call. Time off the RV passes without effect.
func settle() -> void:
	if not is_instance_valid(clock): return
	var hours := maxf(0.0, clock.elapsed_seconds - _settled) / HOUR
	_settled = clock.elapsed_seconds
	if not can_operate() or not is_inside_tree(): return
	var open_sky := _under_open_sky()
	plant.lit = _has_light(open_sky)
	var wet_hours := minf(hours, plant.water)
	plant.water -= wet_hours
	if open_sky and clock.weather.sample().y > 0.0: plant.water = definition.water_hours
	if plant.planted and plant.lit: plant.growth = minf(1.0, plant.growth + wet_hours / definition.growth_hours)
	_remember()
	_show_plant()

func is_ripe() -> bool:
	return plant.planted and plant.growth >= 1.0

func is_dry() -> bool:
	return plant.water <= 0.0

func interact(player: Node3D) -> String:
	if not is_fixed: return super.interact(player)
	if not can_operate(): return "Mount the pot in the RV"
	# Older hours count under the old conditions before this one changes them.
	_follow_clock()
	settle()
	if is_ripe(): return _harvest(player)
	if not plant.planted:
		if not _holds(player, [definition.seed_scene]): return "Needs seeds"
		player.consume_active_item()
		plant.merge({"planted": true, "growth": 0.0, "water": definition.water_hours}, true)
		_changed()
		return "Seeds planted"
	if _holds(player, definition.water_scenes):
		plant.water = definition.water_hours
		_changed()
		return "Plant watered"
	if is_dry(): return "The soil is dry. Use a kettle, a water drum or rain"
	return "Growing" if plant.lit else "Too dark to grow. Needs a window or a cabin light"

func interaction_hint(player: Node3D) -> String:
	if not can_operate(): return ""
	if is_ripe(): return "Harvest"
	if not plant.planted: return "Plant seeds" if _holds(player, [definition.seed_scene]) else ""
	return "Water plant" if _holds(player, definition.water_scenes) else "Check plant"

func _harvest(player: Node3D) -> String:
	if player.inventory.items.size() + 2 > PlayerInventory.MAX_SLOTS: return "Free two inventory slots to harvest"
	for scene: PackedScene in [definition.crop_scene, definition.seed_scene]:
		var sample := scene.instantiate() as Item
		player.add_item(sample.definition.display_name, sample.definition.is_large, scene.resource_path)
		sample.free()
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/pickup.tres"), self, PLANT_TOP)
	plant.merge({"planted": false, "growth": 0.0}, true)
	_changed()
	return "Harvested"

func _holds(player: Node3D, scenes: Array) -> bool:
	var path: String = player.inventory.active_item().get("scene_path", "")
	return scenes.any(func(scene: PackedScene) -> bool: return scene.resource_path == path)

func _changed() -> void:
	_remember()
	_show_plant()

func _has_light(open_sky: bool) -> bool:
	if clock.daylight() >= DAYLIGHT and (open_sky or _near_window()): return true
	var rv := get_connected_rv() as Chassis
	if rv == null or not rv.interior_powered.cabin: return false
	var top := to_global(PLANT_TOP)
	return rv.get_equipment().any(func(device: Node) -> bool:
		return device is CabinLightStrip and device.can_operate() and device.global_position.distance_to(top) <= definition.lamp_reach)

func _under_open_sky() -> bool:
	var top := to_global(PLANT_TOP)
	var query := PhysicsRayQueryParameters3D.create(top, top + Vector3.UP * SKY_RAY, 0xFFFFFFFF, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _near_window() -> bool:
	var rv := get_connected_rv()
	if rv == null: return false
	if rv != _windows_rv:
		if is_instance_valid(_windows_rv): _windows_rv.structure_changed.disconnect(_on_structure_changed)
		_windows_rv = rv
		rv.structure_changed.connect(_on_structure_changed)
		_windows_stale = true
	if _windows_stale: _find_windows()
	var top := to_global(PLANT_TOP)
	for pane in _windows:
		if not is_instance_valid(pane) or pane.is_queued_for_deletion(): continue
		var box: AABB = pane.get_aabb()
		var local := pane.to_local(top)
		if pane.to_global(local.clamp(box.position, box.end)).distance_to(top) <= definition.window_reach: return true
	# A missing panel lets in at least as much light as its window did.
	var slots := rv.get_node_or_null("StructureSlots") as RVStructureSlots
	if slots == null: return false
	var inside: Vector3 = rv.to_local(top)
	for slot in RVStructureSlots.layout():
		if slots.occupant(slot.id) != null: continue
		var local: Vector3 = slot.pose.affine_inverse() * inside
		var half: Vector3 = slot.size * 0.5
		if local.distance_to(local.clamp(slot.center - half, slot.center + half)) <= definition.window_reach: return true
	return false

func _on_structure_changed() -> void:
	_windows_stale = true

func _find_windows() -> void:
	_windows_stale = false
	_windows.clear()
	for panel in _windows_rv.get_children():
		if not panel is RVStructurePanel or panel.is_destroyed: continue
		for mesh: MeshInstance3D in panel.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh != null and mesh.get_active_material(0) == GLASS: _windows.append(mesh)

## The plant and the soil are the only status display.
func _show_plant() -> void:
	var soil := find_child("Soil", true, false) as MeshInstance3D
	if soil != null: soil.set_surface_override_material(0, null if is_dry() else _wet_soil(soil))
	var stage := ""
	var size := 1.0
	if plant.planted:
		if is_ripe(): stage = "Ripe"
		elif plant.growth >= YOUNG_FROM:
			stage = "Young"
			size = remap(plant.growth, YOUNG_FROM, 1.0, 0.7, 1.5)
		else:
			stage = "Sprout"
			size = remap(plant.growth, 0.0, YOUNG_FROM, 0.6, 1.8)
		if is_dry(): stage += "Dry"
	if stage != _shown:
		_shown = stage
		if _look != null:
			_look.free()
			_look = null
		if not stage.is_empty():
			var stages := PLANT.instantiate()
			_look = stages.find_child(stage, true, false)
			_look.owner = null
			_look.get_parent().remove_child(_look)
			stages.free()
			add_child(_look)
	if _look == null: return
	# Scale from the soil, not from the pot's base.
	var ground := soil.get_aabb().end.y if soil != null else 0.0
	_look.scale = Vector3.ONE * size
	_look.position.y = ground * (1.0 - size)

static var _wet: Material

static func _wet_soil(soil: MeshInstance3D) -> Material:
	if _wet == null:
		_wet = soil.mesh.surface_get_material(0).duplicate()
		_wet.albedo_color = _wet.albedo_color.darkened(0.55)
		_wet.roughness = 0.55
	return _wet

func _enter_tree() -> void:
	# A move between worlds can change the clock. The first entry is _ready's.
	if is_node_ready() and not presentation_only: _follow_clock.call_deferred()
