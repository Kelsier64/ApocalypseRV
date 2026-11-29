extends VehicleBody3D
class_name Chassis

enum Rollover { UPRIGHT, SIDE, INVERTED }

const PARKING_HOLD_MAX_SPEED := 0.5
const PARKING_HOLD_RESPONSE := 40.0
const ENGINE_SPEED_WEAR_THRESHOLD := 0.6
const MIN_ENGINE_SPEED_SCALE := 0.4
const ENGINE_IDLE_RPM := 750.0
const ENGINE_REDLINE_RPM := 4200.0
const ENGINE_MAX_RPM := 4800.0
const HANDBRAKE_SOUND: SoundEvent = preload("res://assets/audio/events/rv/handbrake.tres")
const SWITCH_SOUND: SoundEvent = preload("res://assets/audio/events/rv/light_switch.tres")
const INSTALL_SOUND: SoundEvent = preload("res://assets/audio/events/rv/install.tres")
const PUNCTURE_SOUND: SoundEvent = preload("res://assets/audio/events/rv/puncture.tres")
# Chassis-local cab points for the driver's lever and the ceiling light switch.
const LEVER_POSITION := Vector3(-0.1, 1, -4)
const SWITCH_POSITION := Vector3(0, 2.2, -4)

@export var max_engine_force: float = 5000.0
@export var max_speed: float = 35.0
@export var max_braking_force: float = 100.0
@export var parking_braking_force: float = 300.0
@export_range(0.01, 2.0) var brake_apply_seconds: float = 0.35
@export_range(0.01, 2.0) var brake_release_seconds: float = 0.15
@export_range(0.01, 2.0) var throttle_apply_seconds: float = 0.45
@export_range(0.01, 2.0) var throttle_release_seconds: float = 0.2
@export var steering_response: float = 3.5
@export var steering_return_response: float = 5.0
var throttle_input: float = 0.0
var _free_rev_pedal := 0.0
@export_range(0.0, 1.0) var vibration_strength := 0.5
@export_range(0.2, 1.0) var instrument_brightness := 0.65
@export var cabin_light_draw := 0.03
@export var work_light_draw := 0.04
@export var service_light_draw := 0.04
var interior_requested := {"cabin": true, "service": false}
var interior_powered := {"cabin": false, "service": false}
var _last_road_position := Vector3.INF
var _road_speed := 0.0
var _impact_velocity := Vector3.ZERO
var _impact_angular_velocity := Vector3.ZERO
signal vehicle_impact(kind: String, speed_loss: float, damage: float)
var _vehicle_impacts := VehicleImpact.new()
var _crash_damage := RVCrashDamage.new()
var _hull := RVHullCollision.new()
var hull_scrape_speed := 0.0
var _impact_age := 0.0
var _impact_position := Vector3.INF
var _suspension_before := Vector3.ZERO
var _suspension_angular_before := Vector3.ZERO
var _suspension_pending := false
var _was_impact_frozen := false
var _monster_impacts: Dictionary = {}
var _monster_impact_times: Dictionary = {}
var _monster_explosion_impacts: Dictionary = {}
@export var is_player_driving: bool = false
var _player_driver: Node3D
@export var handling_profile: RVHandlingProfile = preload("res://rv/handling_profile.tres")
var max_steering: float:
	get: return handling_profile.max_steering
var drivetrain := RVDrivetrain.new()
var wind_load := RVWindLoad.new()
var _terrain_field: WorldField

# --- WHEEL SLOT SYSTEM ---
# Godot VehicleBody3D convention: -Z = forward, +X = left
const WHEEL_SLOTS: Array[Dictionary] = [
	{"name": "Wheel_FL", "position": Vector3(1.5, -0.5, -3.75), "steering": true, "traction": false},
	{"name": "Wheel_FR", "position": Vector3(-1.5, -0.5, -3.75), "steering": true, "traction": false},
	{"name": "Wheel_RL", "position": Vector3(1.5, -0.5, 3.0), "steering": false, "traction": true},
	{"name": "Wheel_RR", "position": Vector3(-1.5, -0.5, 3.0), "steering": false, "traction": true},
]
const WHEEL_HITBOX_SCRIPT: String = "res://rv/wheel_hitbox.gd"
const WHEEL_PROP_SCENE: String = "res://props/wheel.tscn"
const WHEEL_RADIUS: float = 0.7
const WHEEL_WIDTH: float = 0.5

@export var wheel_wear_per_meter: float = 0.002
@export var pre_install_wheels: bool = true

var installed_wheels: Array = [null, null, null, null]
var wheel_health: Array[float] = [100.0, 100.0, 100.0, 100.0]
var wheel_ids: Array[String] = [InstanceIds.create(), InstanceIds.create(), InstanceIds.create(), InstanceIds.create()]
var wheel_item_data: Array[Dictionary] = [{}, {}, {}, {}]

# --- INVENTORY & POWER ---
signal inventory_changed(item_name: String, new_amount: int)
signal fuel_changed(current: float, max_value: float)
signal power_changed(current: float, max_value: float)
signal battery_exchanged(socket_id: String, previous_id: String, installed_id: String)
signal cabin_lights_changed(enabled: bool, source: Node)
signal engine_repair_committed(engine_id: String, kit_id: String)
signal wheel_removed(slot: int, item_id: String)
signal wheel_installed(slot: int, item_id: String)
signal refuel_committed(port_id: String, can_id: String, empty_id: String, amount: float)

# Session-local policy; production defaults and checkpoint data stay finite.
var unlimited_materials := false
var unlimited_fuel := false
var unlimited_power := false
var storage := MaterialStorage.new()
var inventory: Dictionary:
	get: return storage.items
	set(value): storage.items = value.duplicate(true)

var persistent_id: String = InstanceIds.create()
var energy := VehicleEnergy.new(self)
@export var material_capacity: int = 300
@export var item_capacity: int = 24
@export var max_fuel: float = 100.0
@export var current_fuel: float = 100.0
var stored_items: Array[Dictionary] = []

var current_power: float:
	get: return energy.battery.charge if energy.battery else 0.0
	set(value):
		if energy.battery: energy.battery.charge = clampf(value, 0.0, energy.battery.capacity)
var max_power: float:
	get: return energy.battery.capacity if energy.battery else 0.0
	set(value):
		if energy.battery: energy.battery.capacity = maxf(value, 0.0)
var handbrake: bool = true
var gear: int = 1
var base_mass: float = 3000.0
var control_override: Dictionary = {}
@export var allow_test_controls: bool = false

@export var fuel_idle_burn_per_second: float = 0.04
@export var fuel_drive_burn_per_second: float = 0.9
@export var power_parked_drain_per_second: float = 0.15
@export var fuel_per_gas_can: float = 30.0

var headlights_requested: bool = false
var brake_input: float = 0.0
var lamps_powered: bool = false
@export var starter_kits: bool = false
var engine_bay: Node3D
var rear_ramp: Node3D
signal equipment_changed
signal structure_changed
var equipment_registry: Array[Node] = []

func register_equipment(equipment: Node) -> void:
	if not equipment is Item or equipment.presentation_only or not equipment.is_fixed: return
	if not equipment_registry.has(equipment):
		equipment_registry.append(equipment)
		equipment_changed.emit()

func unregister_equipment(equipment: Node) -> void:
	equipment_registry.erase(equipment)
	equipment_changed.emit()

func get_equipment() -> Array[Node]:
	var result: Array[Node] = []
	for equipment in equipment_registry:
		if is_instance_valid(equipment) and not equipment.is_queued_for_deletion() and is_ancestor_of(equipment) and equipment.is_fixed and not equipment.presentation_only:
			result.append(equipment)
	return result

func get_structures() -> Array[Node]:
	var result: Array[Node] = []
	for child in get_children():
		if child is RVStructurePanel and not child.is_queued_for_deletion(): result.append(child)
	return result

func clear_destroyed_hull_slot(slot: String) -> void:
	_hull.disable_slot(slot)

func queue_destroyed_hull_slot(slot: String) -> void:
	clear_destroyed_hull_slot.call_deferred(slot)

func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = maxi(max_contacts_reported, 128)
	collision_mask |= TreeImpact.SHRUB_LAYER
	var mirrors := Node3D.new()
	mirrors.name = "Mirrors"
	mirrors.set_script(load("res://rv/vehicle_mirrors.gd"))
	add_child(mirrors)
	var sound := Node3D.new()
	sound.name = "Audio"
	sound.set_script(load("res://rv/vehicle_audio.gd"))
	add_child(sound)
	var work_lights := Node3D.new()
	work_lights.name = "WorkLighting"
	work_lights.set_script(load("res://rv/work_lighting.gd"))
	add_child(work_lights)
	if starter_kits:
		for i in range(2): stored_items.append({"name": "Engine Repair Kit", "is_large": false, "scene_path": "res://props/engine_repair_kit.tscn", "state": {"id": InstanceIds.create(), "condition": 100.0}})
		stored_items.append({"name": "Recovery Jack", "is_large": false, "scene_path": RecoveryJack.SCENE, "state": {"id": InstanceIds.create(), "condition": 100.0}})
	engine_bay = get_node("EngineBay")
	rear_ramp = get_node_or_null("RearRamp")
	for body in find_children("*", "StaticBody3D", true, false):
		add_collision_exception_with(body)
		body.add_collision_exception_with(self)
	base_mass = mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = handling_profile.base_center_of_mass
	add_to_group(Groups.RV)
	add_to_group(Groups.CHASSIS)
	add_to_group(Groups.MONSTER_DAMAGEABLE)
	for child in find_children("*", "Item", true, false):
		register_equipment(child)
	current_fuel = clampf(current_fuel, 0.0, max_fuel)
	current_power = clampf(current_power, 0.0, max_power)
	fuel_changed.emit(current_fuel, max_fuel)
	power_changed.emit(current_power, max_power)
	for slot_index in range(WHEEL_SLOTS.size()):
		_create_wheel_socket(slot_index)
	_hull.install_wheel_guards(self)
	if pre_install_wheels:
		for i in range(WHEEL_SLOTS.size()):
			_create_wheel_at(i)
	_hull.sync.call_deferred(self)

func get_engine() -> EngineState:
	return engine_bay.installed_engine if is_instance_valid(engine_bay) else null

func has_working_engine() -> bool:
	return get_engine() != null and get_engine().health > 0.0

func road_speed() -> float:
	# Wheel constraint impulses can leave a small reported velocity even while
	# parked. Instruments measure actual movement, excluding suspension travel.
	return _road_speed

func engine_rpm() -> float:
	if not energy.engine_running or not has_working_engine() or not has_usable_fuel():
		return 0.0
	if gear == 0 or handbrake or drive_blocked():
		return lerpf(ENGINE_IDLE_RPM, ENGINE_MAX_RPM, _free_rev_pedal)
	return clampf(drivetrain.shaft_rpm(self), ENGINE_IDLE_RPM, ENGINE_MAX_RPM)

func steering_limit(longitudinal_speed: float) -> float:
	var profile := handling_profile
	var speed_factor := 1.0 / (1.0 + pow(longitudinal_speed / profile.steering_speed, 2.0))
	return profile.max_steering * lerpf(profile.high_speed_steering_ratio, 1.0, speed_factor)

## Accelerator the engine is answering: the drive throttle in gear, or the free-rev
## pedal in neutral or with the handbrake on.
func engine_pedal() -> float:
	return maxf(throttle_input, _free_rev_pedal)

## World field the tyres read road surfaces from; null outside a generated world.
func terrain_field() -> WorldField:
	return _terrain_field

## Plays a recorded one-shot from a chassis-local point, the engine bay when none is given.
func feedback(event: SoundEvent, at: Vector3 = Vector3.INF) -> void:
	var sound := get_node_or_null("Audio")
	if sound: sound.play_event(event, at)

## Engine start, gear change and collisions also drive audio state, so they are cues.
func _cue(kind: String, at: Vector3 = Vector3.INF, strength := 0.5) -> void:
	var sound := get_node_or_null("Audio")
	if sound: sound.play_cue(kind, at, strength)

func set_handbrake(value: bool) -> void:
	if handbrake != value: feedback(HANDBRAKE_SOUND, LEVER_POSITION)
	handbrake = value

func toggle_interior_light(kind: String) -> void:
	if interior_requested.has(kind):
		interior_requested[kind] = not interior_requested[kind]
		feedback(SWITCH_SOUND, SWITCH_POSITION)

func interior_light_status(kind: String) -> String:
	var title: String = {"cabin": "Cabin lights", "service": "Service light"}.get(kind, kind)
	return title + " | " + ("Off" if not interior_requested[kind] else ("Powered" if interior_powered[kind] else "On, waiting for power or equipment"))

func comfort_snapshot() -> Dictionary:
	return {"lights": interior_requested.duplicate(), "brightness": instrument_brightness, "vibration": vibration_strength}

func restore_comfort(data: Dictionary) -> void:
	interior_requested = data.lights.duplicate()
	instrument_brightness = data.brightness
	vibration_strength = data.vibration
	interior_powered = {"cabin": false, "service": false}

func engine_start_reason() -> String:
	if rollover_state() != Rollover.UPRIGHT: return "RV overturned: recover it before starting the engine"
	if get_engine() == null: return "No engine installed: use the front engine bay"
	if not has_working_engine(): return "Engine failed: use an Engine Repair Kit or replace the engine"
	if not has_usable_fuel(): return "Fuel exhausted: refill through the fuel inlet"
	return ""

func rollover_state() -> Rollover:
	var upright := global_basis.y.dot(Vector3.UP)
	if upright <= handling_profile.rollover_inverted_up_dot: return Rollover.INVERTED
	if upright <= handling_profile.rollover_side_up_dot: return Rollover.SIDE
	return Rollover.UPRIGHT

func has_usable_fuel() -> bool:
	return unlimited_fuel or current_fuel > 0.0

func take_damage(amount: float) -> void:
	var engine := get_engine()
	if amount <= 0.0 or engine == null: return
	engine.health = maxf(0.0, engine.health - amount)
	if engine.health <= 0.0:
		energy.engine_running = false
		engine_force = 0.0

func exchange_engine(player: Node3D) -> String:
	if not player.can_use_hands(2): return "Engine replacement requires both arms"
	var reason: String = engine_bay.service_reason()
	if not reason.is_empty(): return reason
	var active: Dictionary = player.inventory.active_item()
	var state: Variant = active.get("state", {}).get("engine")
	if not EngineState.valid(state, false): return "Select an engine item first"
	if active.get("scene_path", "") != "res://props/engine_" + state.model + ".tscn" or not active.get("is_large", false): return "Invalid engine item data"
	var incoming := EngineState.new(state)
	incoming.item_data = ItemState.slot_data(active.state)
	var old := get_engine()
	if old:
		player.inventory.items[player.inventory.active_slot] = old.item()
	else:
		player.inventory.consume_active()
	engine_bay.installed_engine = incoming
	feedback(INSTALL_SOUND, engine_bay.position)
	player.refresh_inventory()
	update_load()
	return "Installed " + incoming.definition().display_name

func remove_engine(player: Node3D) -> String:
	if not player.can_use_hands(2): return "Engine removal requires both arms"
	var reason: String = engine_bay.service_reason()
	if not reason.is_empty(): return reason
	var engine := get_engine()
	if engine == null: return "Engine bay is empty"
	var item := engine.item()
	if not player.add_item(item.name, true, item.scene_path, item.state): return "Cannot remove engine: inventory full or already carrying a large item"
	engine_bay.installed_engine = null
	feedback(INSTALL_SOUND, engine_bay.position)
	energy.engine_running = false
	update_load()
	return "Engine removed"

func drive_blocked() -> bool:
	return rear_ramp != null and rear_ramp.blocks_driving()

func save_block_reason() -> String:
	var structures := get_node_or_null("StructureSlots")
	if structures and structures.is_building(): return "Saving unavailable during structure construction"
	if not engine_bay.get_node("Hatch").stable(): return "Saving unavailable while the service hatch is moving"
	if rear_ramp and not rear_ramp.stable(): return "Saving unavailable: ramp is moving or blocked"
	return ""

# --- INVENTORY MANAGEMENT ---
func update_storage_capacity() -> void:
	storage.capacity = maxi(0, material_capacity)

func add_item(item_name: String, amount: int) -> bool:
	return deposit_materials({item_name: amount})

func deposit_materials(amounts: Dictionary, refund: bool = false) -> bool:
	# Refund callers supply the amount actually paid, independently of cheats now.
	update_storage_capacity()
	if not storage.deposit(amounts, refund):
		return false
	for key in amounts:
		inventory_changed.emit(key, storage.items[key])
	return true

func has_materials(costs: Dictionary) -> bool:
	return storage.valid_amounts(costs) if unlimited_materials else storage.has_materials(costs)

func deduct_materials(costs: Dictionary) -> bool:
	if unlimited_materials:
		return storage.valid_amounts(costs)
	if not storage.deduct(costs):
		return false
	for key in costs:
		inventory_changed.emit(key, storage.items[key])
	return true

func get_item_count(item_name: String) -> int:
	return int(storage.items.get(item_name, 0))

func get_all_items() -> Dictionary:
	return storage.items.duplicate()

func get_battery_socket() -> BatterySocket:
	# One connected battery per vehicle; no fallback battery lives in the chassis.
	for device in get_equipment():
		if device is BatterySocket and device.can_operate() and device.installed_battery:
			return device
	for device in get_equipment():
		if device is BatterySocket and device.can_operate():
			return device
	return null

func store_player_item(player: Node3D, index: int) -> bool:
	if index < 0 or index >= player.inventory.items.size():
		return false
	var item: Dictionary = player.inventory.items[index]
	var burns_away := DisposableLight.lit_flare(item)
	if not burns_away and stored_items.size() >= item_capacity: return false
	if item.get("state", {}).has("materials"): return false
	if index == player.inventory.active_slot and player.has_method("_sync_held_item_state"):
		player._sync_held_item_state()
		item = player.inventory.items[index]
	if not VehicleSnapshot.valid_item(item): return false
	if index <= player.inventory.active_slot:
		player._set_flashlight_off_at(player.inventory.active_slot)
	if item.get("scene_path", "") == "res://props/flashlight.tscn":
		player._set_flashlight_off_at(index)
		item = player.inventory.items[index]
	if not burns_away: stored_items.append(item.duplicate(true))
	player.inventory.items.remove_at(index)
	player.inventory.active_slot = mini(player.inventory.active_slot, maxi(0, player.inventory.items.size() - 1))
	player.refresh_inventory()
	return true

func take_stored_item(player: Node3D, index: int) -> bool:
	if index < 0 or index >= stored_items.size(): return false
	var item: Dictionary = stored_items[index]
	if not VehicleSnapshot.valid_item(item): return false
	if not player.can_use_hands(2 if item.is_large else 1): return false
	if not player.add_item(item.name, item.is_large, item.scene_path, item.state): return false
	stored_items.remove_at(index)
	player.refresh_inventory()
	return true

# --- DRIVING ---
func vehicle_impact_point_velocity(point: Vector3) -> Vector3:
	if _impact_age <= 0.0: return ClimbMath.point_velocity(self, point)
	var centre := global_transform * center_of_mass
	return _impact_velocity + _impact_angular_velocity.cross(point - centre)

func suspension_incoming_velocity(point: Vector3) -> Vector3:
	# VehicleBody3D uses the chassis origin to measure damper velocity.
	return _suspension_before + _suspension_angular_before.cross(point - global_position)

func queue_monster_impact(monster: Node3D, normal: Vector3, point: Vector3, approach: float, charges_damage: bool = true) -> void:
	if not is_instance_valid(monster) or not normal.is_finite() or not point.is_finite() or not is_finite(approach): return
	if approach <= 0.1 or normal.is_zero_approx(): return
	var id := monster.get_instance_id()
	if _vehicle_impacts.clock - _monster_impact_times.get(id, -10.0) < 1.0: return
	_monster_impacts[id] = weakref(monster)
	_monster_impact_times[id] = _vehicle_impacts.clock
	if not charges_damage:
		_monster_explosion_impacts[id] = true
		# Yielding barrels still make contact before the separate blast resolves.
		_present_collision(normal.normalized(), approach * 0.35, point)

func queue_explosive_item_impact(item: Item, normal: Vector3, point: Vector3, approach: float) -> void:
	# Exploding cargo uses the same once-only yielding motion as a mimic. Its
	# shared blast resolver owns engine damage, never the ordinary body budget.
	queue_monster_impact(item, normal, point, approach, false)

func _present_collision(direction: Vector3, loss: float, point := Vector3.INF) -> void:
	var strength := clampf(loss / 12.0, 0.0, 1.0)
	_cue("crash", to_local(point) if point.is_finite() else Vector3.INF, strength)
	if not is_instance_valid(_player_driver): return
	var seat: Node3D = _player_driver.seated_in
	if is_instance_valid(seat):
		seat.cabin_impact(direction, strength)

func _settle_vehicle_impact(kind: String, loss: float, key: String = "", incoming_limit: float = INF, slot: String = "", wheel: int = -1, direction := Vector3.ZERO, point := Vector3.INF) -> void:
	if _impact_age < 0.75: return
	var paid := VehicleImpact.damage(loss, kind)
	var effective_loss := loss
	if not key.is_empty():
		var result := _vehicle_impacts.record(key, loss, kind, incoming_limit)
		if result.is_empty(): return
		paid = result.damage
		effective_loss = result.loss
	if paid <= 0.0: return
	RVCrashDamage.apply(self, paid, slot, wheel)
	_present_collision(direction, minf(effective_loss, loss), point)
	vehicle_impact.emit(kind, effective_loss, paid)

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_vehicle_impacts.advance(state.step)
	wind_load.apply(self, state)
	if _impact_position.is_finite() and state.transform.origin.distance_to(_impact_position) > maxf(10.0, _impact_velocity.length() * state.step * 4.0):
		_vehicle_impacts.reset()
		_crash_damage.reset()
		_impact_age = 0.0
		_impact_velocity = state.linear_velocity
		_impact_angular_velocity = state.angular_velocity
	_impact_position = state.transform.origin
	_impact_age += state.step
	for id in _monster_impact_times.keys():
		if _vehicle_impacts.clock - _monster_impact_times[id] > 2.0: _monster_impact_times.erase(id)
	var pass_through := false
	var new_trunks := {}
	var solid_normals: Array[Vector3] = []
	var contacts: Array[Dictionary] = []
	for contact in range(state.get_contact_count()):
		var collider := state.get_contact_collider_object(contact) as Node
		if collider == null: continue
		var normal := state.get_contact_local_normal(contact)
		var offset := state.get_contact_local_position(contact) - state.transform.origin - state.center_of_mass
		# Keep the incoming speed: the contact solver may already have stopped us.
		var incoming := _impact_velocity + _impact_angular_velocity.cross(offset)
		var current := state.get_contact_local_velocity_at_position(contact)
		var velocity := incoming if incoming.dot(normal) < current.dot(normal) else current
		var shape_index := state.get_contact_collider_shape(contact)
		var target := TreeImpact.target_for(collider)
		var hit := TreeImpact.hit(self, collider, shape_index, velocity, normal)
		if hit: new_trunks["%d:%d" % [collider.get_instance_id(), shape_index]] = TreeImpact.retained_for(target)
		if collider is Monster or collider is OilBarrel:
			collider.receive_vehicle_body_contact(self, -normal, state.get_contact_local_position(contact))
		var owner := RVHullCollision.shape_node(self, state.get_contact_local_shape(contact))
		var slot: String = owner.get_meta(&"rv_hull_slot", "") if owner else ""
		var wheel: int = owner.get_meta(&"rv_wheel_slot", -1) if owner else -1
		contacts.append({"collider": collider, "normal": normal, "target": target, "shape": shape_index, "slot": slot, "wheel": wheel, "hit": hit, "offset": offset, "incoming": incoming})
	# One trunk can report a glancing contact before its frontal hit. Classify
	# blocking normals only after every shape has had a chance to break.
	for contact in contacts:
		var collider: Node = contact.collider
		var normal: Vector3 = contact.normal
		if contact.hit or (contact.target != null and contact.target.vehicle_tree_is_broken(contact.shape)):
			pass_through = true
		elif collider is Monster:
			if collider.vehicle_impact_cooldown > 0.0 and absf(normal.y) < 0.65 and _impact_velocity.slide(Vector3.UP).dot(normal) < -0.1:
				pass_through = true
		elif collider is OilBarrel and collider._explosion_queued:
			pass_through = true
		elif absf(normal.y) < 0.65 and not (collider is RigidBody3D and collider.get_parent() is TreeFall):
			solid_normals.append(normal)
	# The solver has already applied a hard trunk collision. Restore only lost
	# horizontal motion after a trunk yields, retaining a 15% cost per new tree.
	# Other walls/rocks and incomplete contact reports still block the vehicle.
	var incoming_horizontal := _impact_velocity.slide(Vector3.UP)
	var new_monsters := 0
	var charged_monsters := 0
	for id in _monster_impacts:
		var pending: WeakRef = _monster_impacts[id]
		if is_instance_valid(pending.get_ref()) or _monster_explosion_impacts.has(id):
			new_monsters += 1
			if not _monster_explosion_impacts.has(id): charged_monsters += 1
	if new_monsters > 0: pass_through = true
	_monster_impacts.clear()
	_monster_explosion_impacts.clear()
	var yielding_blocked := false
	# Every yielding obstacle keeps its own share of speed: a trunk costs 15%, a fence post far less.
	var trunks_retained := 1.0
	for key in new_trunks: trunks_retained *= float(new_trunks[key])
	if pass_through and state.get_contact_count() < max_contacts_reported and incoming_horizontal.length() > 0.1:
		var direction := incoming_horizontal.normalized()
		var desired := incoming_horizontal.length() * trunks_retained * pow(VehicleImpact.MONSTER_SPEED_RETAINED, new_monsters)
		var correction := direction * (desired - state.linear_velocity.dot(direction))
		yielding_blocked = solid_normals.any(func(normal: Vector3) -> bool: return correction.dot(normal) < -0.05)
		if not yielding_blocked:
			# A probe may notify us before rigid contact; still apply its small
			# impact loss once, while restoring a solver's artificial hard stop.
			if new_monsters > 0 or correction.dot(direction) > 0.0: state.linear_velocity += correction
	elif pass_through:
		yielding_blocked = true
	if not yielding_blocked and incoming_horizontal.length() > 0.1:
		var remaining_loss := maxf(0.0, incoming_horizontal.length() - state.linear_velocity.dot(incoming_horizontal.normalized()))
		var expected_loss := incoming_horizontal.length() * (1.0 - trunks_retained * pow(VehicleImpact.MONSTER_SPEED_RETAINED, new_monsters))
		var scale_loss := minf(1.0, remaining_loss / expected_loss) if expected_loss > 0.0 else 0.0
		var speed := incoming_horizontal.length()
		for key in new_trunks:
			_settle_vehicle_impact("tree", speed * (1.0 - float(new_trunks[key])) * scale_loss, "", INF, "", -1, incoming_horizontal.normalized())
			speed *= float(new_trunks[key])
		for i in range(charged_monsters):
			_settle_vehicle_impact("monster", speed * (1.0 - VehicleImpact.MONSTER_SPEED_RETAINED) * scale_loss, "", INF, "", -1, incoming_horizontal.normalized())
			speed *= VehicleImpact.MONSTER_SPEED_RETAINED
	# Use only true collision normals, after all soft-obstacle restoration.
	# Brake/steering losses tangent to the ground are not impact damage.
	var losses: Dictionary = {}
	var crash_loss := 0.0
	var scrapes: Dictionary = {}
	var overturned := state.transform.basis.y.dot(Vector3.UP) <= handling_profile.rollover_side_up_dot
	for contact in contacts:
		var collider: Node = contact.collider
		if collider is Monster: continue
		if collider is OilBarrel and collider._explosion_queued: continue
		if contact.target != null and contact.target.vehicle_tree_is_broken(contact.shape): continue
		if is_ancestor_of(collider) or (collider is Item and collider.get_connected_rv() == self): continue
		var normal: Vector3 = contact.normal.normalized()
		var closing: float = -contact.incoming.dot(normal)
		var point: Vector3 = state.transform.origin + state.center_of_mass + contact.offset
		if contact.wheel >= 0 and absf(normal.dot(state.transform.basis.x)) > 0.55 and closing >= handling_profile.tire_side_impact_min_speed:
			var wheel_damage := closing ** 2 * handling_profile.tire_side_impact_damage_scale
			if _impact_age >= 0.75:
				var wheel_key := "wheel:%d:%d" % [collider.get_instance_id(), contact.wheel]
				var result := _vehicle_impacts.record(wheel_key, closing, "body", closing)
				if not result.is_empty():
					damage_tire(contact.wheel, minf(wheel_damage, result.damage))
					_present_collision(-normal, closing, point)
			crash_loss = maxf(crash_loss, closing)
			continue
		var ground := normal.y > 0.5
		var key := "ground" if ground else "body:%d" % collider.get_instance_id()
		if not ground: _vehicle_impacts.touch(key)
		if overturned and ground and not contact.slot.is_empty():
			var speed: float = contact.incoming.slide(normal).length()
			scrapes[contact.slot] = maxf(scrapes.get(contact.slot, 0.0), speed)
		if closing < (1.5 if ground else 0.75): continue
		var after := state.linear_velocity + state.angular_velocity.cross(contact.offset)
		var loss: float = maxf(0.0, (after - contact.incoming).dot(normal))
		if ground:
			# Load transfer pitches the chassis during acceleration/braking. A
			# flat-floor contact needs real downward translation, not that pitch.
			if contact.slot.is_empty() and normal.y > 0.98 and -_impact_velocity.dot(normal) < 1.5: continue
			loss = maxf(0.0, loss + state.total_gravity.dot(normal) * state.step)
		if ground and loss < 0.15: continue
		crash_loss = maxf(crash_loss, loss)
		var incoming_limit := maxf(0.0, -_impact_velocity.dot(normal)) if ground and contact.slot.is_empty() else closing
		if not losses.has(key) or losses[key].loss < loss:
			losses[key] = {"loss": loss, "kind": "ground" if ground else "body", "limit": incoming_limit, "slot": contact.slot, "direction": -normal, "point": point}
	for key: String in losses:
		var hit: Dictionary = losses[key]
		_settle_vehicle_impact(hit.kind, hit.loss, key, hit.limit, hit.slot, -1, hit.direction, hit.point)
	if _impact_age >= 0.75:
		_crash_damage.sample(self, _vehicle_impacts.clock, state, _impact_velocity, _impact_angular_velocity, crash_loss)
	hull_scrape_speed = 0.0
	for slot: String in scrapes:
		var speed: float = scrapes[slot]
		hull_scrape_speed = maxf(speed, hull_scrape_speed)
		var amount := maxf(0.0, speed - handling_profile.shell_scrape_min_speed) * handling_profile.shell_scrape_damage_per_meter * state.step
		if amount > 0.0: RVCrashDamage.apply(self, amount, slot, -1)
	_impact_velocity = state.linear_velocity
	_impact_angular_velocity = state.angular_velocity
	_suspension_before = state.linear_velocity
	_suspension_angular_before = state.angular_velocity
	_suspension_pending = true

func _sample_suspension_impact() -> void:
	if freeze != _was_impact_frozen:
		_was_impact_frozen = freeze
		_impact_age = 0.0
		_vehicle_impacts.reset()
		_crash_damage.reset()
		_suspension_pending = false
	if freeze or not _suspension_pending: return
	_suspension_pending = false
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	if state == null: return
	var loss := 0.0
	var incoming_limit := 0.0
	var contact_wheel := -1
	var direction := Vector3.ZERO
	var point := Vector3.INF
	for index in installed_wheels.size():
		var wheel: VehicleWheel3D = installed_wheels[index]
		if wheel == null or not wheel.is_in_contact(): continue
		var normal := wheel.get_contact_normal().normalized()
		if normal.y < 0.5: continue
		var offset := wheel.get_contact_point() - state.transform.origin - state.center_of_mass
		var before := _suspension_before + _suspension_angular_before.cross(offset)
		if -before.dot(normal) < 1.5: continue
		if normal.y > 0.98 and -_suspension_before.dot(normal) < 1.5: continue
		var after := state.linear_velocity + state.angular_velocity.cross(offset)
		var shock := (after - before).dot(normal) + state.total_gravity.dot(normal) * state.step
		if shock > loss:
			loss = shock
			contact_wheel = index
			direction = -normal
			point = wheel.get_contact_point()
		incoming_limit = maxf(incoming_limit, -_suspension_before.dot(normal))
	if loss >= 0.15:
		_settle_vehicle_impact("ground", loss, "ground", incoming_limit, "", contact_wheel, direction, point)
		if _impact_age >= 0.75:
			_crash_damage.sample(self, _vehicle_impacts.clock, state, _suspension_before, _suspension_angular_before, loss)
	# Incoming velocity for the next solver callback must include suspension
	# and wheel traction impulses applied after _integrate_forces.
	_impact_velocity = state.linear_velocity
	_impact_angular_velocity = state.angular_velocity

func set_driving_state(state: bool, driver: Node3D = null) -> void:
	is_player_driving = state
	_player_driver = driver if state else null

func consume_fuel(amount: float) -> bool:
	if amount < 0.0 or not is_finite(amount):
		return false
	if unlimited_fuel:
		return true
	if current_fuel + 0.000001 < amount:
		return false
	current_fuel -= amount
	fuel_changed.emit(current_fuel, max_fuel)
	return true

func add_fuel(amount: float) -> float:
	if amount <= 0.0 or not is_finite(amount):
		return 0.0
	var accepted := minf(amount, maxf(0.0, max_fuel - current_fuel))
	current_fuel += accepted
	fuel_changed.emit(current_fuel, max_fuel)
	return accepted

func consume_power(amount: float) -> bool:
	var result := energy.consume_power(amount)
	if result: power_changed.emit(current_power, max_power)
	return result

func add_power(amount: float) -> float:
	var added := energy.add_power(amount)
	if added > 0.0: power_changed.emit(current_power, max_power)
	return added

func has_usable_power(required: float = 0.01) -> bool:
	return energy.has_usable_power(required)

func step_energy_system(drive_input: float, _braking_input: float, _steering_input: float, delta: float) -> bool:
	var result := energy.step(self, drive_input, delta)
	fuel_changed.emit(current_fuel, max_fuel)
	power_changed.emit(current_power, max_power)
	return result

func set_engine_running(running: bool) -> bool:
	if running and not engine_start_reason().is_empty():
		return false
	if running and not energy.engine_running: _cue("start")
	energy.engine_running = running
	return true

func exchange_battery(player: Node3D, socket: BatterySocket = null) -> bool:
	if socket == null: socket = get_battery_socket()
	if socket == null or socket.get_connected_rv() != self or not socket.can_operate() or socket.has_other_battery() or linear_velocity.length() > 0.5:
		return false
	var active: Dictionary = player.inventory.active_item()
	if active.get("name") not in [ItemNames.BATTERY, ItemNames.BATTERY_LARGE] or not active.get("state", {}).has("battery"):
		return false
	var next := BatteryState.new(active.state.battery)
	next.condition = clampf(float(active.state.get("condition", next.condition)), 0.0, 100.0)
	next.scene_path = active.scene_path
	next.item_data = ItemState.slot_data(active.state)
	var old := socket.installed_battery
	if old:
		player.inventory.items[player.inventory.active_slot] = old.item()
	else:
		player.inventory.consume_active()
	socket.installed_battery = next
	feedback(INSTALL_SOUND, socket.position)
	player.refresh_inventory()
	power_changed.emit(current_power, max_power)
	battery_exchanged.emit(socket.persistent_id, old.id if old else "", next.id)
	return true

func remove_battery_to_player(player: Node3D, socket: BatterySocket = null) -> bool:
	if not player.can_use_hands(): return false
	if socket == null: socket = get_battery_socket()
	if socket == null or socket.get_connected_rv() != self or not socket.can_operate() or linear_velocity.length() > 0.5 or socket.installed_battery == null:
		return false
	var item := socket.installed_battery.item()
	if not player.add_item(item.name, item.is_large, item.scene_path, item.state):
		return false
	socket.installed_battery = null
	feedback(INSTALL_SOUND, socket.position)
	power_changed.emit(0.0, 0.0)
	return true

func _physics_process(delta: float) -> void:
	for item in stored_items:
		DisposableLight.advance_record(item, delta)
	_hull.sync(self)
	if rollover_state() != Rollover.UPRIGHT: energy.engine_running = false
	if _terrain_field == null:
		var domain := WorldActorSnapshot.domain(self)
		var generator := domain.get_node_or_null("WorldGenerator") if domain else null
		if generator: _terrain_field = generator.get("field")
	_sample_suspension_impact()
	if _last_road_position.is_finite() and delta > 0:
		var displacement := global_position - _last_road_position
		var speed := displacement.slide(global_basis.y).length() / delta
		_road_speed = lerpf(_road_speed, speed, 1.0 - exp(-delta * 8.0)) if speed < max_speed * 4.0 else 0.0
	_last_road_position = global_position
	update_load()
	for index in range(4):
		var wheel: VehicleWheel3D = installed_wheels[index]
		if wheel and wheel.is_in_contact():
			wheel_health[index] = maxf(0.0, wheel_health[index] - linear_velocity.length() * delta * wheel_wear_per_meter)
			_update_wheel_condition(index)
	var throttle := 0.0
	var braking_input := 0.0
	var turn := 0.0
	if is_player_driving:
		throttle = Input.get_action_strength("move_forward")
		braking_input = Input.get_action_strength("move_back")
		turn = Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
	var scripted_controls := allow_test_controls and not control_override.is_empty()
	if scripted_controls:
		throttle = control_override.get("throttle", 0.0)
		braking_input = control_override.get("brake", 0.0)
		turn = control_override.get("steering", 0.0)
	if driver_controls_locked():
		throttle = 0.0
		braking_input = 0.0
		turn = 0.0
	elif is_player_driving and not scripted_controls and is_instance_valid(_player_driver) and _player_driver.has_method("hallucinated_driving_input"):
		var applied: Vector2 = _player_driver.hallucinated_driving_input(turn, throttle if braking_input == 0.0 else 0.0)
		turn = applied.x
		throttle = applied.y
	var drive_engaged := gear != 0 and not handbrake and not drive_blocked() and rollover_state() == Rollover.UPRIGHT
	var pedal := clampf(throttle, 0.0, 1.0) if braking_input == 0.0 else 0.0
	var target_throttle := pedal if drive_engaged else 0.0
	var throttle_response := throttle_apply_seconds if target_throttle > throttle_input else throttle_release_seconds
	throttle_input = move_toward(throttle_input, target_throttle, delta / maxf(0.01, throttle_response))
	var rev_pedal := pedal if not drive_engaged and energy.engine_running else 0.0
	var rev_response := throttle_apply_seconds if rev_pedal > _free_rev_pedal else throttle_release_seconds
	_free_rev_pedal = move_toward(_free_rev_pedal, rev_pedal, delta / maxf(0.01, rev_response))
	var drive := throttle_input if drive_engaged else 0.0
	var brake_response := brake_apply_seconds if braking_input > brake_input else brake_release_seconds
	brake_input = move_toward(brake_input, clampf(braking_input, 0.0, 1.0), delta / maxf(0.01, brake_response))
	var can_drive := step_energy_system(drive, braking_input, absf(turn), delta)
	var longitudinal_speed := absf(linear_velocity.dot(global_basis.z))
	var response := steering_return_response if is_zero_approx(turn) else steering_response
	steering = lerpf(steering, clampf(turn, -1.0, 1.0) * steering_limit(longitudinal_speed), 1.0 - exp(-response * delta))
	engine_force = 0.0
	var parking := handbrake or drive_blocked()
	var braking_strength := parking_braking_force if parking else brake_input * max_braking_force
	brake = braking_strength * 60.0 * delta
	if can_drive and drive > 0.0 and brake_input == 0.0 and (is_player_driving or scripted_controls):
		engine_force = drivetrain.drive_force(self, drive)
	# Preserve the chassis control readouts while disabling the solver's wheel impulses.
	for wheel: VehicleWheel3D in installed_wheels:
		if wheel: wheel.brake = 0.0
	if not freeze and not sleeping:
		drivetrain.step(self, _terrain_field, delta, parking, can_drive and drive_engaged)
	else:
		drivetrain.slip_speed = 0.0
		hull_scrape_speed = 0.0
	if parking and brake > 0.0:
		_hold_parking_brake()

func _hold_parking_brake() -> void:
	if freeze or sleeping: return
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	if state == null: return
	var velocity := state.linear_velocity
	if velocity.length() > PARKING_HOLD_MAX_SPEED: return
	var support_normal := Vector3.ZERO
	var supports := 0
	for wheel: VehicleWheel3D in installed_wheels:
		if wheel == null or not wheel.is_in_contact(): continue
		if not wheel.get_contact_body() is StaticBody3D: continue
		var normal := wheel.get_contact_normal()
		if normal.y <= 0.5: continue
		support_normal += normal
		supports += 1
	if supports < 3: return
	support_normal = support_normal.normalized()
	# Wheel impulses have already run. Ease out residual drift and counter
	# the next step's downhill gravity without fighting suspension travel.
	var response := 1.0 - exp(-state.step * PARKING_HOLD_RESPONSE)
	var correction := (velocity * response + state.total_gravity * state.step).slide(support_normal)
	linear_velocity = velocity - correction.limit_length(brake * supports / mass)
	_impact_velocity = linear_velocity

# --- WHEEL MANAGEMENT ---
func install_wheel() -> bool:
	for i in range(installed_wheels.size()):
		if installed_wheels[i] == null:
			wheel_health[i] = 100.0
			wheel_ids[i] = InstanceIds.create()
			wheel_item_data[i] = {}
			_create_wheel_at(i)
			return true
	return false

func remove_wheel(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= installed_wheels.size():
		return
	var wheel: VehicleWheel3D = installed_wheels[slot_index]
	if wheel == null:
		return
	installed_wheels[slot_index] = null
	drivetrain.spin[slot_index] = 0.0
	wheel.queue_free()

func get_installed_wheel_count() -> int:
	var count: int = 0
	for w in installed_wheels:
		if w != null:
			count += 1
	return count

func _create_wheel_at(slot_index: int) -> void:
	if installed_wheels[slot_index] != null:
		return

	var slot: Dictionary = WHEEL_SLOTS[slot_index]

	var wheel := VehicleWheel3D.new()
	wheel.name = slot["name"]
	wheel.position = slot["position"]
	wheel.wheel_friction_slip = 0.0
	wheel.wheel_rest_length = handling_profile.suspension_rest_length
	wheel.suspension_travel = handling_profile.suspension_travel
	wheel.suspension_stiffness = handling_profile.suspension_stiffness
	wheel.suspension_max_force = handling_profile.max_suspension_force
	wheel.damping_compression = handling_profile.compression_damping
	wheel.damping_relaxation = handling_profile.rebound_damping
	wheel.wheel_radius = WHEEL_RADIUS

	var wheel_visual: Node3D = preload("res://rv/visuals/wheel.tscn").instantiate()
	wheel_visual.name = "WheelMesh"
	# The visual scene uses a 0.5 m radius; retain the existing wheel physics.
	wheel_visual.scale = Vector3(WHEEL_WIDTH / 0.4, WHEEL_RADIUS / 0.5, WHEEL_RADIUS / 0.5)
	wheel.add_child(wheel_visual)


	add_child(wheel)
	installed_wheels[slot_index] = wheel
	_update_wheel_condition(slot_index)

func _create_wheel_socket(slot_index: int) -> void:
	var hitbox := StaticBody3D.new()
	hitbox.name = "WheelSocket%d" % slot_index
	hitbox.position = WHEEL_SLOTS[slot_index].position
	hitbox.collision_layer = 2
	hitbox.collision_mask = 0
	hitbox.set_script(load(WHEEL_HITBOX_SCRIPT))
	hitbox.slot_index = slot_index
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = WHEEL_RADIUS + 0.1
	shape.shape = sphere
	hitbox.add_child(shape)
	add_child(hitbox)

func install_wheel_from_player(player: Node3D, slot: int = -1) -> bool:
	if not player.can_use_hands(): return false
	if linear_velocity.length() > 0.5 or energy.engine_running or player.get_active_item_name() != ItemNames.WHEEL:
		return false
	if slot < 0:
		slot = installed_wheels.find(null)
	if slot < 0 or slot >= 4 or installed_wheels[slot] != null:
		return false
	var state: Dictionary = player.inventory.active_item().get("state", {})
	var item_count: int = player.inventory.items.size()
	player.consume_active_item()
	if player.inventory.items.size() != item_count - 1:
		return false
	wheel_health[slot] = clampf(float(state.get("condition", 100.0)), 0.0, 100.0)
	wheel_ids[slot] = state.get("id", InstanceIds.create())
	wheel_item_data[slot] = ItemState.slot_data(state)
	_create_wheel_at(slot)
	_update_wheel_condition(slot)
	wheel_installed.emit(slot, wheel_ids[slot])
	return true

func remove_wheel_to_world(slot: int) -> bool:
	if slot < 0 or slot >= 4 or installed_wheels[slot] == null or linear_velocity.length() > 0.5 or energy.engine_running:
		return false
	var scene := load(WHEEL_PROP_SCENE) as PackedScene
	var container := WorldEntities.get_container(self)
	if scene == null or container == null:
		return false
	var prop := scene.instantiate() as Item
	if prop == null: return false
	var state := wheel_item_data[slot].duplicate(true)
	state.merge({"id": wheel_ids[slot], "condition": wheel_health[slot]}, true)
	prop.restore_item_state(state)
	var outward: Vector3 = global_basis.x * signf(WHEEL_SLOTS[slot].position.x)
	var output: Vector3 = to_global(WHEEL_SLOTS[slot].position) + outward * 1.1 + Vector3.UP
	container.add_child(prop)
	prop.global_position = output
	prop.linear_velocity = ClimbMath.point_velocity(self, output) + outward
	remove_wheel(slot)
	wheel_removed.emit(slot, prop.persistent_id)
	return true

func _update_wheel_condition(slot: int) -> void:
	var wheel: VehicleWheel3D = installed_wheels[slot]
	if wheel:
		TireDynamics.update_condition(self, slot)

func puncture_wheel(slot: int) -> bool:
	if slot < 0 or slot >= 4 or installed_wheels[slot] == null or wheel_health[slot] <= 0.0:
		return false
	wheel_health[slot] = 0.0
	_update_wheel_condition(slot)
	feedback(PUNCTURE_SOUND, WHEEL_SLOTS[slot].position)
	return true

func damage_tire(slot: int, damage: float) -> void:
	if installed_wheels[slot] == null or damage <= 0.0: return
	if damage >= minf(wheel_health[slot], handling_profile.tire_impact_puncture_damage):
		puncture_wheel(slot)
	else:
		wheel_health[slot] -= damage
		_update_wheel_condition(slot)

func tire_warning() -> String:
	var issues := PackedStringArray()
	for slot in range(4):
		var label: String = TireDynamics.NAMES[slot]
		if installed_wheels[slot] == null: issues.append(label + " wheel missing")
		elif wheel_health[slot] <= 0.0: issues.append(label + " tire flat")
		elif wheel_health[slot] < 30.0: issues.append(label + " tire worn")
	return ", ".join(issues) + " | Stop the vehicle and switch off the engine to repair or replace tires." if not issues.is_empty() else ""

func update_load() -> void:
	# Only installed engine/equipment affect vehicle load. Batteries, fuel and
	# stored items keep their own state but do not contribute mass or moment.
	var total := base_mass
	var weighted := handling_profile.base_center_of_mass * base_mass
	if get_engine():
		total += get_engine().definition().weight
		weighted += engine_bay.position * get_engine().definition().weight
	for device in get_equipment():
		if not device.is_being_placed and not device.is_destroyed:
			total += device.mass
			weighted += _installed_position(device) * device.mass
	for part in get_structures():
		if not part.is_destroyed:
			total += part.mass
			weighted += _installed_position(part) * part.mass
	if not is_equal_approx(mass, total): mass = total
	var next_center := weighted / total
	if not center_of_mass.is_equal_approx(next_center): center_of_mass = next_center

func _installed_position(device: Node3D) -> Vector3:
	# Compose local transforms: world-to-local round trips lose precision far
	# down the highway and repeatedly rewrite an otherwise unchanged COM.
	var point := device.position
	var parent := device.get_parent() as Node3D
	while parent != null and parent != self:
		point = parent.transform * point
		parent = parent.get_parent() as Node3D
	return point

func set_gear(next: int) -> bool:
	next = clampi(next, -1, 4)
	if next < 0 and linear_velocity.length() > 0.5:
		return false
	if gear < 0 and next > 0 and linear_velocity.length() > 0.5:
		return false
	if gear != next: _cue("gear", LEVER_POSITION)
	gear = next
	return true

func driver_controls_locked() -> bool:
	for player in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not player.has_method("is_grabbed"): continue
		if not is_instance_valid(player.seated_in) or ClimbMath.find_rv_ancestor(player.seated_in) != self: continue
		if player.is_grabbed() or player.is_player_dead or (player.has_method("can_drive") and not player.can_drive()) or (player.has_method("is_gameplay_input_blocked") and player.is_gameplay_input_blocked()):
			return true
	return false
