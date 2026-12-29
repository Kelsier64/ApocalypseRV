extends Item

signal section_viewed(player: Node3D, section: String)

var ui_instance: Node = null
var current_user: Node3D = null
var prepare_terminal: Callable
@export var power_cost_per_open: float = 0.2

func _ready():
	can_be_destroyed = false
	super._ready()
	if presentation_only: return
	
	# Pre-create the UI instance but keep it hidden
	var ui_scene = load("res://equipment/tablet_ui.tscn")
	if ui_scene:
		ui_instance = ui_scene.instantiate()
		ui_instance.visible = false
		add_child(ui_instance)
		ui_instance.close_requested.connect(_close_ui)
		ui_instance.section_presented.connect(_section_presented)

func _section_presented(section: String) -> void:
	if not is_instance_valid(current_user) or not is_instance_valid(ui_instance): return
	if not ui_instance.is_management_active() or not ui_instance._owns_session(): return
	if section != ui_instance.current_page: return
	section_viewed.emit(current_user, section)

# Called by player_interact when E is held for 1 second
func interact_hold(player: Node3D):
	if not player.can_use_hands() or not can_operate() or not is_instance_valid(ui_instance) or ui_instance.visible:
		return
	if not player.enter_ui_mode():
		return
	# Charge the opening fee when available without blocking access.
	consume_rv_power(power_cost_per_open)
	current_user = player
	player.grab_started.connect(_close_ui)
	player.body_state_changed.connect(_on_body_state_changed)
	ui_instance.visible = true
	ui_instance.on_open()
	if prepare_terminal.is_valid(): prepare_terminal.call(ui_instance)

func is_management_active() -> bool:
	return is_instance_valid(ui_instance) and ui_instance.is_management_active()

func _close_ui() -> void:
	var rv := get_connected_rv()
	if is_instance_valid(rv):
		var slots := rv.get_node_or_null("StructureSlots")
		if slots and is_instance_valid(slots.get("construction")):
			slots.construction.cancel_for(self)
	if is_instance_valid(ui_instance):
		if ui_instance.visible and is_inside_tree(): get_node("/root/Sfx").ui(&"close")
		ui_instance.dismiss_popups()
		ui_instance.visible = false
	if is_instance_valid(current_user):
		if current_user.grab_started.is_connected(_close_ui): current_user.grab_started.disconnect(_close_ui)
		if current_user.body_state_changed.is_connected(_on_body_state_changed): current_user.body_state_changed.disconnect(_on_body_state_changed)
		current_user.exit_ui_mode()
	current_user = null

func take_damage(_amount: float) -> void:
	pass

func _on_service_stopped() -> void:
	_close_ui()

func _on_body_state_changed() -> void:
	if is_instance_valid(current_user) and not current_user.can_use_hands(): _close_ui()

func _physics_process(_delta: float) -> void:
	if is_instance_valid(current_user):
		if not can_operate() or current_user.is_player_dead:
			_close_ui()
