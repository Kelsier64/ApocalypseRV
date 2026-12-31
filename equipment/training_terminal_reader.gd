extends Node
## A reading session over the original inventory record, never an Item actor.
const UI = preload("res://equipment/training_terminal_ui.gd")
const SCENE := "res://equipment/training_terminal.tscn"
var current_user: Node3D
var record: Dictionary
var ui_instance: CanvasLayer
static func open(player: Node3D) -> Node:
	var item: Dictionary = player.inventory.active_item()
	var path: String = item.get("scene_path", "")
	if path not in [SCENE, FieldTerminal.SCENE] or not ItemState.valid(path, item.get("state", {})): return null
	var state: Dictionary = item.state.get("training_terminal", {})
	if not item.state.get("enabled", true) or item.state.condition <= 0 or (path == SCENE and state.internal_charge < 0.2): return null
	if not player.can_use_hands() or not player.enter_ui_mode(): return null
	var reader = new()
	reader.current_user = player
	reader.record = item
	# All changes are written to the inventory dictionary, not the held preview.
	if path == SCENE: state.internal_charge = maxf(0.0, state.internal_charge - 0.2)
	player.add_child(reader)
	return reader

func _ready() -> void:
	ui_instance = CanvasLayer.new()
	ui_instance.set_script(UI)
	add_child(ui_instance)
	ui_instance.close_requested.connect(_close_ui)
	current_user.grab_started.connect(_close_ui)
	current_user.body_state_changed.connect(_validate_user)
	current_user.tree_exiting.connect(_close_ui)
	ui_instance.on_open()

func _user_valid() -> bool:
	if not is_instance_valid(current_user) or not current_user.is_inside_tree() or is_queued_for_deletion(): return false
	if current_user.is_player_dead or current_user.is_grabbed() or not current_user.can_use_hands() or not current_user.in_ui_mode: return false
	if not is_same(current_user.inventory.active_item(), record): return false
	if not ItemState.valid(record.scene_path, record.get("state", {})): return false
	if not record.state.get("enabled", true) or record.state.condition <= 0.0: return false
	return record.scene_path == FieldTerminal.SCENE or record.state.training_terminal.internal_charge > 0.0

func _validate_user() -> void:
	if not _user_valid(): _close_ui()

func _physics_process(_delta: float) -> void:
	_validate_user()

func _close_ui() -> void:
	if is_instance_valid(ui_instance): ui_instance.visible = false
	if is_instance_valid(current_user):
		if current_user.grab_started.is_connected(_close_ui): current_user.grab_started.disconnect(_close_ui)
		if current_user.body_state_changed.is_connected(_validate_user): current_user.body_state_changed.disconnect(_validate_user)
		if current_user.tree_exiting.is_connected(_close_ui): current_user.tree_exiting.disconnect(_close_ui)
		current_user.exit_ui_mode()
	current_user = null
	queue_free()

func _exit_tree() -> void:
	if is_instance_valid(current_user): _close_ui()
