extends RefCounted
class_name RepairOperation
## Hold H while looking at damaged hardware. Resources commit only on completion.

const REPAIR_SOUND: SoundEvent = preload("res://assets/audio/events/rv/repair_done.tres")
const TAPE_SOUND: SoundEvent = preload("res://assets/audio/events/actions/tape.tres")
const PATCH_SOUND: SoundEvent = preload("res://assets/audio/events/actions/patch.tres")
const DUCT_TAPE := "res://props/repair/duct_tape.tscn"
const TIRE_PATCH_KIT := "res://props/repair/tire_patch_kit.tscn"
const TAPE_SECONDS := 3.0
const PATCH_SECONDS := 4.0
const TAPE_HP := 40.0
const STOP_SPEED := 0.5
var target: Node = null
var progress: float = 0.0
var repair_item_id: String = ""
var repaired_engine_id: String = ""
var _original_engine: EngineState = null
var message: String = ""
const DURATION := 2.0
const COST := {"Metal Parts": 2}
var field_active := false
var _field_wheel: VehicleWheel3D
var _field_committed := false
var _tools: SoundLoop

## The panel and the part being serviced can disappear at completion. Anchor
## the sound to their owner so a committed repair can still finish audibly.
static func tool_loop(owner: Node3D) -> SoundLoop:
	var tools := SoundLoop.new()
	tools.bus = &"Effects"
	tools.stream = preload("res://assets/audio/actions/panel_work.wav")
	tools.base_db = -12.0
	preload("res://assets/audio/attenuation/vehicle.tres").apply(tools)
	owner.add_child(tools)
	return tools

func step(player: Node3D, candidate: Node, held: bool, delta: float) -> void:
	_advance(player, candidate, held, delta)
	if progress > 0.0 and not field_active and is_instance_valid(target):
		if not is_instance_valid(_tools): _tools = tool_loop(player)
		_tools.global_position = target.global_position
		_tools.set_level(1.0)
	elif is_instance_valid(_tools) and _tools.playing:
		_tools.stop()

func _advance(player: Node3D, candidate: Node, held: bool, delta: float) -> void:
	if not held:
		cancel()
		return
	if _field_committed: return
	if player.has_method("can_use_hands") and not player.can_use_hands():
		cancel()
		message = "Repair requires a usable arm"
		return
	if not is_instance_valid(candidate) or candidate.is_queued_for_deletion() or player.get_player_mode() != player.PlayerMode.NORMAL:
		cancel()
		return
	var item: Dictionary = player.inventory.active_item()
	var duration := _field_duration(item.get("scene_path", ""), candidate)
	if duration > 0.0:
		_step_field(player, candidate, item, duration, delta)
		return
	if field_active: cancel()
	if not candidate.has_method("repair_health"):
		cancel()
		return
	if candidate.has_method("repair_requirement"):
		_step_engine(player, candidate, delta)
		return
	var rv := RVConnection.resolve(candidate)
	if rv == null or rv.linear_velocity.length() > STOP_SPEED or rv.energy.engine_running:
		progress = 0.0
		message = "Repair: stop vehicle and switch engine off"
		return
	if target != candidate:
		target = candidate
		progress = 0.0
	if not candidate.needs_repair():
		progress = 0.0
		message = "No repair needed"
		return
	if not rv.has_materials(COST):
		progress = 0.0
		message = "Repair needs 2 Metal Parts"
		return
	progress += delta
	message = "Repair %.0f%% | 2 Metal Parts" % [minf(100.0, progress / DURATION * 100.0)]
	if progress >= DURATION:
		if rv.deduct_materials(COST):
			candidate.repair_health(60.0)
			rv.feedback(REPAIR_SOUND, rv.to_local(candidate.global_position))
		progress = 0.0

func cancel() -> void:
	if is_instance_valid(_tools) and _tools.playing: _tools.stop()
	target = null
	progress = 0.0
	repair_item_id = ""
	repaired_engine_id = ""
	_original_engine = null
	field_active = false
	_field_wheel = null
	_field_committed = false
	message = ""

static func field_hint(player: Node3D, candidate: Node) -> String:
	if not player.can_use_hands(): return ""
	match _field_duration(player.inventory.active_item().get("scene_path", ""), candidate):
		TAPE_SECONDS: return "Hold to tape panel"
		PATCH_SECONDS: return "Hold to patch tire"
	return ""

static func _field_duration(path: String, candidate: Node) -> float:
	if path == DUCT_TAPE and candidate is RVStructurePanel: return TAPE_SECONDS
	if path == TIRE_PATCH_KIT and (candidate is WheelHitbox or (candidate is Item and candidate.scene_file_path == Chassis.WHEEL_PROP_SCENE)):
		return PATCH_SECONDS
	return 0.0

func _step_field(player: Node3D, candidate: Node, item: Dictionary, duration: float, delta: float) -> void:
	var rv := RVConnection.resolve(candidate) as Chassis
	var wheel: VehicleWheel3D
	if candidate is WheelHitbox and rv != null:
		wheel = rv.installed_wheels[candidate.slot_index]
	var reason := _field_refusal(player, candidate, rv, wheel)
	if not reason.is_empty():
		cancel()
		message = reason
		return
	var item_id: String = item.get("state", {}).get("id", "")
	if item_id.is_empty(): return
	if not field_active or target != candidate or repair_item_id != item_id or _field_wheel != wheel:
		cancel()
		field_active = true
		target = candidate
		repair_item_id = item_id
		_field_wheel = wheel
	progress += delta
	message = "%s %.0f%%" % [item.name, minf(100.0, progress / duration * 100.0)]
	if progress + 0.000001 < duration or not player.inventory.consume_active(): return
	cancel()
	_field_committed = true
	if candidate is RVStructurePanel:
		candidate.set_health(candidate.current_health + TAPE_HP)
	elif candidate is WheelHitbox:
		candidate.repair_health(100.0)
	else:
		(candidate as Item).condition = 100.0
	var sound := TAPE_SOUND if candidate is RVStructurePanel else PATCH_SOUND
	if rv != null:
		rv.feedback(sound, rv.to_local(candidate.global_position))
	else:
		player.get_node("/root/Sfx").play(sound, candidate)
	player.refresh_inventory()

static func _field_refusal(player: Node3D, candidate: Node, rv: Chassis, wheel: VehicleWheel3D) -> String:
	if player.locomotion_state == player.LocomotionState.CLIMBING: return "Repair requires a free hand"
	if rv != null and rv.linear_velocity.length() > STOP_SPEED: return "Repair: stop vehicle"
	if candidate is RVStructurePanel:
		if not candidate.can_operate() or rv.get_node("StructureSlots").occupant(candidate.mount_slot) != candidate:
			return "Rebuild this panel at the tablet"
		return "No repair needed" if candidate.current_health >= candidate.max_health else ""
	if candidate is WheelHitbox:
		if wheel == null: return "No tire installed"
		return "No repair needed" if not candidate.needs_repair() else ""
	var loose := candidate as Item
	if loose.is_destroyed or loose.is_being_placed or loose.presentation_only or is_instance_valid(loose.processing_owner):
		return "Tire unavailable"
	if loose.linear_velocity.length() > STOP_SPEED: return "Repair: wait for tire to stop"
	return "No repair needed" if loose.condition >= 100.0 else ""

func _step_engine(player: Node3D, candidate: Node, delta: float) -> void:
	var reason: String = candidate.repair_requirement(player)
	if not reason.is_empty():
		progress = 0.0
		message = reason
		return
	var item_id: String = player.inventory.active_item().get("state", {}).get("id", "")
	var engine_id: String = candidate.installed_engine.id
	if target != candidate or repair_item_id != item_id or repaired_engine_id != engine_id or _original_engine != candidate.installed_engine:
		target = candidate
		progress = 0.0
		repair_item_id = item_id
		repaired_engine_id = engine_id
		_original_engine = candidate.installed_engine
	candidate.rv.set_handbrake(true)
	progress += delta
	message = "Repair %.0f%%" % minf(100.0, progress / 3.0 * 100.0)
	if progress >= 3.0:
		var item_count: int = player.inventory.items.size()
		var original_health: float = _original_engine.health
		if candidate.repair_requirement(player).is_empty() and candidate.installed_engine == _original_engine and player.inventory.active_item().get("state", {}).get("id", "") == repair_item_id and player.inventory.consume_active():
			candidate.repair_health(150.0)
			if candidate.installed_engine == _original_engine and _original_engine.health > original_health and player.inventory.items.size() == item_count - 1:
				candidate.rv.engine_repair_committed.emit(repaired_engine_id, repair_item_id)
			candidate.rv.feedback(REPAIR_SOUND, candidate.rv.to_local(candidate.global_position))
			player.refresh_inventory()
		progress = 0.0
