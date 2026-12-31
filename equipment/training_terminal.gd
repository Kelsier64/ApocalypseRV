extends Item
class_name TrainingTerminal
## Mounted and portable readers share the same searchable field manual.
const UI = preload("res://equipment/training_terminal_ui.gd")
@export var power_cost_per_open: float = 0.2
var ui_instance: CanvasLayer
var current_user: Node3D
var _portable := {"internal_charge": 100.0}

func _ready() -> void:
	super._ready()
	if presentation_only: return
	ui_instance = CanvasLayer.new()
	ui_instance.set_script(UI)
	ui_instance.visible = false
	add_child(ui_instance)
	ui_instance.close_requested.connect(_close_ui)
	availability_changed.connect(_validate_user)
	removing.connect(_close_ui)

func capture_item_state() -> Dictionary:
	var state := super.capture_item_state()
	state["training_terminal"] = _portable.duplicate(true)
	return state

func restore_item_state(state: Dictionary) -> void:
	var saved: Variant = state.get("training_terminal")
	if not ItemState.valid_training_terminal(saved): return
	_close_ui()
	super.restore_item_state(state)
	_portable = saved.duplicate(true)

func interact(player: Node3D) -> String:
	return pickup(player) if not is_fixed else ""

func pickup(player: Node3D) -> String:
	if not can_pickup(player): return "Cannot pick up: item unavailable or inventory full."
	if scene_file_path.is_empty(): return "Cannot pick up: item has no saved scene."
	if not player.add_prop_item(self, scene_file_path): return "Cannot pick up: free an inventory slot first."
	queue_free()
	return "Picked up " + item_name

func can_operate() -> bool:
	if is_queued_for_deletion() or is_instance_valid(processing_owner): return false
	return not presentation_only and is_fixed and enabled and not support_lost and not is_being_placed and not is_destroyed and current_health > 0.0

func _has_power(amount: float = 0.01) -> bool:
	var rv := get_connected_rv()
	return (rv != null and rv.has_usable_power(amount)) or (_portable.internal_charge > 0.0 and _portable.internal_charge >= amount)

func _consume_open_power() -> bool:
	var rv := get_connected_rv()
	if rv != null and rv.has_usable_power(power_cost_per_open): return rv.consume_power(power_cost_per_open)
	if not _has_power(power_cost_per_open): return false
	_portable.internal_charge = maxf(0.0, _portable.internal_charge - power_cost_per_open)
	return true

func interact_hold(player: Node3D) -> void:
	if not is_instance_valid(player) or not player.can_use_hands() or not WorldEntities.same_world(self, player): return
	if not can_operate() or not is_instance_valid(ui_instance) or ui_instance.visible: return
	if not _has_power(power_cost_per_open): return
	if not player.enter_ui_mode(): return
	if not _consume_open_power():
		player.exit_ui_mode()
		return
	current_user = player
	player.grab_started.connect(_close_ui)
	player.body_state_changed.connect(_on_body_state_changed)
	player.tree_exiting.connect(_close_ui)
	ui_instance.visible = true
	ui_instance.on_open()

func is_management_active() -> bool:
	# Vehicle structure construction remains exclusively authorized by rvctl.
	return false

func _user_valid() -> bool:
	if not is_instance_valid(current_user) or not current_user.is_inside_tree(): return false
	if not can_operate() or not WorldEntities.same_world(self, current_user): return false
	if current_user.is_player_dead or current_user.is_grabbed() or not current_user.can_use_hands() or not current_user.in_ui_mode: return false
	return _has_power()

func _validate_user() -> void:
	if is_instance_valid(current_user) and not _user_valid(): _close_ui()

func _on_body_state_changed() -> void:
	_validate_user()

func _physics_process(_delta: float) -> void:
	_validate_user()

func _on_service_stopped() -> void:
	_close_ui()

func _close_ui() -> void:
	if is_instance_valid(ui_instance): ui_instance.visible = false
	if is_instance_valid(current_user):
		if current_user.grab_started.is_connected(_close_ui): current_user.grab_started.disconnect(_close_ui)
		if current_user.body_state_changed.is_connected(_on_body_state_changed): current_user.body_state_changed.disconnect(_on_body_state_changed)
		if current_user.tree_exiting.is_connected(_close_ui): current_user.tree_exiting.disconnect(_close_ui)
		current_user.exit_ui_mode()
	current_user = null

func begin_world_transfer() -> void:
	_close_ui()
	super.begin_world_transfer()

func _exit_tree() -> void:
	_close_ui()
	super._exit_tree()
