extends RayCast3D
## The player owns a key gesture. Looking away cancels it; holding never repeats.
const PLACE_HINTS := {
	"LMB": "Place", "RMB / Esc": "Cancel", "Q / E": "Rotate", "Hold Shift": "Fine rotation",
	"Arrows": "Nudge", "R": "Switch mode",
}
const ACTION_PROMPT_BOTTOM := -170.0
const TERMINAL_PROMPT_BOTTOM := -122.0

@onready var player = get_parent().get_parent()
var repair := RepairOperation.new()
var repair_label: Label
var action_progress: ProgressBar
var action_panel: PanelContainer
var aim_marker: CenterContainer
var _control_hints_enabled := false
var _control_hints := preload("res://player/control_hints.gd").new()
var demo_key_hints: Callable
var _e_was_pressed := false
var _f_was_pressed := false
var _e_target: Node
var _f_target: Node
var _e_time := 0.0
var _f_time := 0.0
var _e_done := false
var _f_done := false
var _repair_release_required := false
var _recovery_message := ""
var _recovery_message_time := 0.0
var _lifting_jack: RecoveryJack
var _winch: RecoveryWinch
var _driving: GroundAnchor
var _driver_panel: PanelContainer
var _driver_hint: Label
var _input_edges: Array[Dictionary] = []

func _ready() -> void:
	# The camera can sit outside the controller capsule and look back through
	# its shoulder. RayCast excludes its Camera3D parent, not the player body.
	add_exception(player)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	HUDVisibility.attach(layer)
	aim_marker = CenterContainer.new()
	aim_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aim_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(aim_marker)
	var dot := Label.new()
	dot.text = "+"
	dot.add_theme_font_size_override("font_size", 20)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aim_marker.add_child(dot)
	# Use the hotbar's logical coordinates while keeping the reticle at native size.
	var prompt_layer := CanvasLayer.new()
	prompt_layer.layer = layer.layer
	add_child(prompt_layer)
	HUDVisibility.attach(prompt_layer)
	var screen := Control.new()
	screen.theme = RVTerminalTheme.hud(16)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_layer.add_child(screen)
	UILayout.attach(prompt_layer, screen)
	var panel := PanelContainer.new()
	action_panel = panel
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.position = Vector2(-380, ACTION_PROMPT_BOTTOM)
	panel.size = Vector2(760, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	action_progress = ProgressBar.new()
	action_progress.custom_minimum_size = Vector2(180, 6)
	action_progress.show_percentage = false
	action_progress.hide()
	box.add_child(action_progress)
	repair_label = _label(box, 16)
	panel.hide()
	_driver_panel = PanelContainer.new()
	_driver_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_driver_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_driver_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_driver_panel.position = Vector2(-380, -24)
	layer.add_child(_driver_panel)
	_driver_panel.theme = screen.theme
	_driver_hint = _label(_driver_panel, 16)
	_driver_panel.hide()
	_control_hints.name = "ControlHints"
	add_child(_control_hints)

func _input(event: InputEvent) -> void:
	if not player.controls.is_local() or not event.is_action_pressed("toggle_control_hints") or player.is_gameplay_input_blocked(): return
	if player.get_player_mode() in [player.PlayerMode.UI, player.PlayerMode.DEAD, player.PlayerMode.RESTING]: return
	set_control_hints_enabled(not _control_hints_enabled)
	get_viewport().set_input_as_handled()

func set_control_hints_enabled(enabled: bool) -> void:
	_control_hints_enabled = enabled
	if not enabled: _control_hints.hide()

func _update_control_hints(obj: Node = null, blocked := false) -> void:
	if not _control_hints_enabled: return
	if blocked:
		_control_hints.hide()
		return
	match player.get_player_mode():
		player.PlayerMode.SEATED:
			var bindings := demo_key_hints.call(true) as Dictionary if demo_key_hints.is_valid() else {}
			if bindings.is_empty() and player.seated_in.has_method("driving_hints"):
				bindings = player.seated_in.driving_hints()
			_control_hints.present(bindings, str(bindings.keys().front()) if not bindings.is_empty() else "")
		player.PlayerMode.PLACING:
			_control_hints.present(PLACE_HINTS)
		player.PlayerMode.GRABBED:
			if player.grab_control.accepting:
				_control_hints.present({"Tap Space": "Repeat to break free"})
			else:
				_control_hints.hide()
		player.PlayerMode.NORMAL:
			_show_on_foot_hints(obj)
		player.PlayerMode.RESTING:
			if player.sitting.active(): _control_hints.present(player.sitting.hints())
			else: _control_hints.hide()
		_:
			_control_hints.hide()

func _show_on_foot_hints(obj: Node) -> void:
	if player.locomotion_state == player.LocomotionState.CLIMBING:
		_control_hints.present({"W": "Climb", "S": "Descend", "Space": "Let go"})
		return
	if player.is_cheat_flying():
		_control_hints.present({"W A S D": "Fly", "Space": "Ascend", "Ctrl": "Descend", "Shift": "Fly faster"})
		return
	var bindings := {}
	var held: Dictionary = player.inventory.active_item()
	var can_place: bool = not held.is_empty() and player.can_use_hands(2 if held.get("is_large", false) else 1)
	if not held.is_empty(): bindings["G"] = "Drop"
	_add_target_hints(obj, bindings, can_place)
	var preferred := ""
	# The intake area can occlude the recycler body along the interaction ray.
	var recycler := obj.get_parent() if obj is Area3D and obj.name == &"HopperArea" else obj
	if recycler is Item and recycler.scene_file_path == "res://equipment/scrapper.tscn" and recycler.is_fixed and can_place and not held.get("is_large", false):
		bindings["G"] = "Drop into recycler"
		preferred = "G"
	if obj is RelayControl and can_place and obj.takes_held(player):
		bindings["G"] = "Put item in"
		preferred = "G"
	if _can_drive_anchor(obj):
		bindings["E"] = "Hold to drive in anchor"
	elif _carries_hook() and obj != _winch and RecoveryWinch.takes_hook(obj) and _winch.aim_fault(obj, get_collider_shape(), get_collision_point()).is_empty():
		bindings["E"] = "Attach hook"
	var repair_hint := RepairOperation.field_hint(player, obj)
	if not repair_hint.is_empty(): bindings["H"] = repair_hint
	if can_place:
		if not held.get("is_large", false) and not bindings.has("F"): bindings["F"] = "Place"
		if player.held_item_node is Flashlight:
			bindings["RMB"] = "Turn off" if player.held_item_node.switched_on else "Turn on"
		elif player.held_item_node is SurveyTablet:
			bindings["RMB"] = "Open radar"
		elif player.held_item_node is DisposableLight:
			var light_hint: String = player.held_item_node.activation_hint()
			if not light_hint.is_empty(): bindings["RMB"] = light_hint
		elif player.held_item_node is TrainingTerminal or player.held_item_node is FieldTerminal:
			bindings["RMB"] = "Read"
		elif player.weapon.can_use():
			bindings["RMB"] = "Hold to aim"
		else:
			var use_hint: String = player.consumables.use_hint(player)
			if not use_hint.is_empty(): bindings["RMB"] = use_hint
	if demo_key_hints.is_valid():
		var lesson: Dictionary = demo_key_hints.call(false)
		if not lesson.is_empty():
			bindings.merge(lesson, true)
			preferred = lesson.keys().front()
	_control_hints.present(bindings, preferred)

func _add_target_hints(obj: Node, bindings: Dictionary, can_place: bool) -> void:
	if not is_instance_valid(obj) or obj.is_queued_for_deletion() or not _can_interact(obj): return
	if obj is PlantedStrikeDud:
		bindings["E"] = "Hold to pull out dud"
		return
	if RecoveryJack.deployment_target(player, obj) != null:
		bindings["E"] = "Hold to deploy jack"
		return
	if obj is RecoveryJack:
		bindings["E"] = "Pick up / hold to lift RV"
		return
	if obj is RecoveryWinch and obj.is_fixed:
		bindings["E"] = "Start / stop reeling in" if obj.linked() else ("Put hook back" if obj.busy() else "Take winch hook")
		if obj.busy(): bindings["Hold F"] = "Retract hook"
		elif obj.can_pickup(player): bindings["Hold F"] = "Detach"
		return
	if obj is Item and obj.is_fixed:
		match obj.scene_file_path:
			Item.VEHICLE_TERMINAL_SCENE:
				bindings["Hold E"] = "Open vehicle terminal"
				return
			SurveyTablet.SCENE:
				bindings["E"] = "Open radar"
				return
	if obj is Item and not obj.is_fixed:
		bindings["E"] = "Pick up (burns out)" if obj.scene_file_path == DisposableLight.FLARE and obj.enabled else "Pick up"
		return
	if obj is BunkerCache:
		bindings["E"] = "Hold to search"
		return
	if obj is BunkerGenerator or obj is BunkerAlarmBox or obj is RelayControl:
		bindings["E"] = obj.interaction_hint(player)
		return
	var has_tap := obj is RestFurniture or obj is BatterySocket or (not obj is Item and obj.has_method("interact"))
	if obj is DispatchSpeaker:
		bindings["E"] = "Key handset" if obj.aims_at_handset(get_collision_point()) else "Change volume"
	elif obj is DispatchScreen:
		bindings["E"] = "Repeat message" if obj.aims_at_key(get_collision_point()) else "Open list"
	elif obj is PlantPot or obj is ChargingDock:
		var device_hint: String = obj.interaction_hint(player)
		if not device_hint.is_empty(): bindings["E"] = device_hint
	elif _held_delivery(obj):
		bindings["E"] = "Hold to feed item"
	elif _uses_hold(obj):
		bindings["E"] = "Use / hold to service" if has_tap else "Hold to use"
	elif has_tap:
		bindings["E"] = "Interact"
	if obj is Item and obj.can_pickup(player):
		bindings["F"] = "Place / hold to detach" if can_place else "Hold to detach"

func _label(parent: Node, font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 760
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _physics_process(delta: float) -> void:
	var e_pressed: bool = player.controls.pressed("interact")
	var f_pressed: bool = player.controls.pressed("place_equipment")
	var repair_pressed: bool = player.controls.pressed("repair")
	if not repair_pressed: _repair_release_required = false
	var blocked: bool = player.is_gameplay_input_blocked()
	_recovery_message_time = maxf(0.0, _recovery_message_time - delta)
	_driver_panel.hide()
	if blocked or player.get_player_mode() != player.PlayerMode.NORMAL:
		cancel_input_gestures()
		aim_marker.visible = not blocked and player.get_player_mode() == player.PlayerMode.PLACING
		repair_label.text = ""
		action_panel.hide()
		if not blocked and player.get_player_mode() == player.PlayerMode.SEATED:
			var rv := ClimbMath.find_rv_ancestor(player.seated_in) as Chassis
			if rv and rv.winch:
				_driver_hint.text = rv.winch.driver_hint()
				_driver_panel.visible = not _driver_hint.text.is_empty()
		_update_control_hints(null, blocked)
		return
	aim_marker.show()
	target_position = Vector3(0, 0, -3.0)
	var obj: Node = ChargingDock.control_for(get_collider()) if is_colliding() else null
	if is_instance_valid(obj) and obj.is_queued_for_deletion(): obj = null
	action_progress.hide()
	if not player.mirrored: repair.step(player, obj, repair_pressed and not _repair_release_required, delta)
	repair_label.text = repair.message
	var edges := _input_edges.duplicate()
	_input_edges.clear()
	for edge in edges:
		if player.get_player_mode() != player.PlayerMode.NORMAL: break
		var target: Node = edge.target.get_ref() if edge.target else null
		_step_buttons(target, edge.pressed if edge.key == "e" else _e_was_pressed, edge.pressed if edge.key == "f" else _f_was_pressed, 0.0)
	if player.get_player_mode() == player.PlayerMode.NORMAL:
		_step_buttons(obj, e_pressed, f_pressed, delta)
		_step_anchor(e_pressed, delta)
	if repair_label.text.is_empty(): repair_label.text = _recovery_prompt(obj)
	var terminal_name := _aimed_terminal_name(obj)
	if repair_label.text.is_empty(): repair_label.text = terminal_name
	if repair_label.text.is_empty() and obj is ChargingDock and obj.is_fixed: repair_label.text = obj.readout()
	var bottom := TERMINAL_PROMPT_BOTTOM if repair_label.text == terminal_name and not terminal_name.is_empty() else ACTION_PROMPT_BOTTOM
	if not is_equal_approx(action_panel.offset_bottom, bottom):
		action_panel.offset_top = bottom - action_panel.size.y
		action_panel.offset_bottom = bottom
	repair_label.visible = not repair_label.text.is_empty()
	action_panel.visible = player.get_player_mode() == player.PlayerMode.NORMAL and (action_progress.visible or repair_label.visible)
	_update_control_hints(obj)

func _unhandled_input(event: InputEvent) -> void:
	if player.acts_on_keys(): take_input(event)

func take_input(event: InputEvent) -> void:
	if player.is_gameplay_input_blocked():
		cancel_input_gestures()
		return
	if event.is_echo() or player.get_player_mode() != player.PlayerMode.NORMAL: return
	var key := "e" if event.is_action("interact") else ("f" if event.is_action("place_equipment") else "")
	if key.is_empty(): return
	force_raycast_update()
	var target: Node = ChargingDock.control_for(get_collider()) if is_colliding() else null
	_input_edges.append({"key": key, "pressed": event.is_pressed(), "target": weakref(target) if is_instance_valid(target) else null})

## The drop key puts the held item into a port the player aims at. False leaves it to fall.
func put_held_item() -> bool:
	force_raycast_update()
	var port := get_collider() as RelayControl if is_colliding() else null
	if port == null or not _can_interact(port) or not port.takes_held(player): return false
	port.put.call(player.inventory.active_item())
	return true

func cancel_input_gestures() -> void:
	_stop_anchor()
	action_progress.hide()
	repair.step(player, null, false, 0.0)
	# A repair press made during any input block must be released too, including
	# one begun after closing settings while another held key keeps the latch.
	_repair_release_required = player.controls.pressed("repair")
	_input_edges.clear()
	_e_target = null
	_f_target = null
	_e_time = 0.0
	_f_time = 0.0
	_e_done = true
	_f_done = true
	_e_was_pressed = player.controls.pressed("interact")
	_f_was_pressed = player.controls.pressed("place_equipment")

func _step_buttons(obj: Node, e_pressed: bool, f_pressed: bool, delta: float) -> void:
	if not is_instance_valid(obj) or not _can_interact(obj): obj = null
	var recovery := RecoveryJack.deployment_target(player, obj)
	var e_obj: Node = recovery if recovery != null else obj
	if not is_instance_valid(_e_target) or e_obj != _e_target or (_e_target is Chassis and recovery == null):
		_e_target = null
	if is_instance_valid(_f_target) and obj != _f_target:
		_f_target = null
		_f_done = true
	if e_pressed and not _e_was_pressed:
		_e_target = e_obj
		_e_time = 0.0
		_e_done = false
		if _can_drive_anchor(e_obj):
			_e_done = true
			if not player.mirrored: _start_anchor(e_obj)
		elif is_instance_valid(e_obj) and not _uses_hold(e_obj):
			_e_done = true
			_invoke(e_obj, "interact")
	if e_pressed and is_instance_valid(_e_target) and not _e_done:
		var duration := PlantedStrikeDud.PULL_TIME if _e_target is PlantedStrikeDud else 1.0
		_e_time += delta
		if _e_time >= duration:
			_e_done = true
			if _held_delivery(_e_target):
				_invoke(_e_target, "accept_held_item")
			elif _wheel_install(_e_target):
				if not player.mirrored: _e_target.install_wheel_from_player(player)
			else:
				_invoke(_e_target, "interact_hold")
		else:
			_show_progress(_e_time / duration)
	if not e_pressed and _e_was_pressed:
		if is_instance_valid(_e_target) and not _e_done and _uses_hold(_e_target):
			_invoke(_e_target, "interact")
		_e_target = null
		_e_time = 0.0
	if f_pressed and not _f_was_pressed and not e_pressed:
		_f_target = obj if obj is Item and obj.is_fixed else null
		_f_time = 0.0
		_f_done = false
	if e_pressed:
		_f_target = null
		_f_done = true
	if f_pressed and not _f_done:
		_f_time += delta
		if _f_time >= 2.0 and is_instance_valid(_f_target):
			_f_done = true
			if player.mirrored: pass
			elif _f_target is RecoveryWinch and _f_target.busy(): _f_target.release("Hook retracted")
			else: _f_target.pickup(player)
		elif is_instance_valid(_f_target):
			_show_progress(_f_time / 2.0)
	if not f_pressed:
		if _f_was_pressed and not _f_done and _f_time < 2.0 and not player.inventory.active_item().is_empty() and not player.mirrored:
			player.enter_equipment_placement()
		_f_target = null
		_f_time = 0.0
	_e_was_pressed = e_pressed
	_f_was_pressed = f_pressed

func _carries_hook() -> bool:
	return is_instance_valid(_winch) and _winch.carrier == player

## An anchor set down with F can be driven in even with the hook in hand.
func _can_drive_anchor(obj: Node) -> bool:
	if is_instance_valid(_driving) or not is_instance_valid(obj) or obj != get_collider(): return false
	if obj is GroundAnchor: return obj.waiting(player)
	return not _carries_hook() and GroundAnchor.offered(player, obj, get_collision_normal())

func _start_anchor(target: Node) -> void:
	var result: Dictionary = target.begin_standing(player) if target is GroundAnchor else GroundAnchor.begin(player, target, get_collision_point(), get_collision_normal())
	_driving = result.get("anchor")
	if _driving == null: _show_recovery_result(result.message)

## Hammering goes on while E is held, wherever the player looks.
func _step_anchor(e_pressed: bool, delta: float) -> void:
	if not is_instance_valid(_driving): return
	if not e_pressed or not player.can_use_hands() or _driving.global_position.distance_to(global_position) > target_position.length() + 0.5:
		_stop_anchor()
		return
	player.hammering = true
	_show_progress(_driving.progress())
	if _driving.drive(delta):
		_driving = null
		player.hammering = false

func _stop_anchor() -> void:
	player.hammering = false
	if is_instance_valid(_driving): _driving.abandon(player)
	_driving = null

func _wheel_install(obj: Node) -> bool:
	return obj.has_method("install_wheel") and player.get_active_item_name() == ItemNames.WHEEL

func _uses_hold(obj: Node) -> bool:
	if obj is PlantedStrikeDud: return true
	if obj is RecoveryJack or (obj is Chassis and RecoveryJack.deployment_target(player, obj) == obj): return true
	if obj is Item and not obj.is_fixed: return false
	return obj.has_method("interact_hold") or _wheel_install(obj) or _held_delivery(obj)

func _held_delivery(obj: Node) -> bool:
	return obj.has_method("accept_held_item") and obj is Item and obj.is_fixed and player.inventory.is_holding_large_item()

func _invoke(obj: Node, method: String) -> void:
	if not is_instance_valid(obj) or obj.is_queued_for_deletion(): return
	# Climbing is the owner's own movement. Everything else happens on the host, which gets the same press.
	if player.mirrored and not obj is RVLadder or player.puppet and obj is RVLadder: return
	if not _can_interact(obj): return
	if obj is PlantedStrikeDud:
		if method == "interact_hold": obj.interact_hold(player)
		return
	if obj is RecoveryWinch and obj.is_fixed:
		if is_instance_valid(_winch) and _winch != obj and _winch.carrier == player:
			_show_recovery_result("Retract the other hook first")
			return
		_winch = obj
		if _winch.linked(): _winch.toggle_motor(player)
		else: _winch.take(player)
		return
	if _carries_hook() and RecoveryWinch.takes_hook(obj) and obj == get_collider():
		_winch.attach(RecoveryWinch.target_shape(obj, get_collider_shape()), get_collision_point())
		return
	if obj is PrintedPlayerBody:
		obj.interact(player)
		return
	if obj is Chassis and method == "interact_hold":
		if is_instance_valid(_lifting_jack) and _lifting_jack.is_lifting(): return
		var result := RecoveryJack.deploy_from_inventory(player, obj)
		_show_recovery_result(result.message, result.get("jack"))
		return
	if obj is RecoveryJack:
		if method == "interact_hold":
			if is_instance_valid(_lifting_jack) and _lifting_jack.is_lifting(): return
			var result: String = obj.interact_hold(player)
			_show_recovery_result(result, obj if obj.is_lifting() else null)
		else:
			var result: String = obj.interact(player)
			if obj.is_queued_for_deletion():
				_recovery_message_time = 0.0
				if player.inventory.active_item().get("scene_path") != RecoveryJack.SCENE:
					_show_recovery_result("Select the Recovery Jack in the hotbar")
			else:
				_show_recovery_result(result)
		return
	if obj is Item and not obj.is_fixed:
		obj.pickup(player)
		return
	if obj is DispatchSpeaker and method == "interact":
		_show_recovery_result(obj.use_panel(get_collision_point()))
		return
	if (obj is PlantPot or obj is ChargingDock) and method == "interact":
		_show_recovery_result(obj.interact(player))
		return
	if obj is DispatchScreen and method == "interact":
		obj.use_panel(player, get_collision_point())
		return
	if not obj.has_method(method): return
	if obj is Item and method == "interact_hold" and not obj.can_operate(): return
	obj.call(method, player)

func _show_recovery_result(message: String, jack: RecoveryJack = null) -> void:
	if player.puppet: Coop.tell_owner(player, &"show_notice", [message])
	_recovery_message = message
	_recovery_message_time = 3.5
	if jack != null and jack != _lifting_jack:
		_lifting_jack = jack
		jack.lift_finished.connect(_on_lift_finished, CONNECT_ONE_SHOT)

func _on_lift_finished(message: String) -> void:
	_lifting_jack = null
	_show_recovery_result(message)

func _recovery_prompt(obj: Node) -> String:
	if is_instance_valid(_lifting_jack) and _lifting_jack.is_lifting(): return _lifting_jack.lift_prompt()
	if obj is RecoveryWinch and obj.is_fixed: return obj.foot_hint(obj)
	if _recovery_message_time > 0.0: return _recovery_message
	if is_instance_valid(_winch):
		var hint := _winch.foot_hint(obj, get_collider_shape(), get_collision_point(), get_collision_normal())
		if not hint.is_empty(): return hint
	if not is_instance_valid(obj) or obj.is_queued_for_deletion(): return ""
	if obj is RecoveryJack and obj.is_lifting(): return obj.lift_prompt()
	if obj is GroundAnchor and obj.waiting(player): return "[Hold E] Drive in"
	return ""

func _aimed_terminal_name(obj: Node) -> String:
	if obj is Item and obj.is_fixed and obj.scene_file_path in [Item.VEHICLE_TERMINAL_SCENE, SurveyTablet.SCENE]:
		return Item.display_label(obj.scene_file_path, obj.item_name)
	return ""

func _show_progress(fraction: float) -> void:
	action_progress.value = clampf(fraction * 100.0, 0.0, 100.0)
	action_progress.show()

func _can_interact(obj: Node) -> bool:
	if obj is PlantedStrikeDud: return obj.can_pull(player)
	if obj is PrintedPlayerBody: return true
	# Existing inventory may still be stored with no arms; withdrawal is
	# gated separately by add_prop_item / the RV storage transaction.
	if obj is Item and not obj.is_fixed: return player.can_use_hands(2 if obj.is_large else 1)
	if obj.get_script() == preload("res://equipment/item_box.gd"): return true
	if obj.get_script() == preload("res://equipment/driver_seat.gd"): return player.can_drive()
	# A fixed control needs one hand; lifting its large body still preflights
	# both hands in Item.pickup, independently of whether E can use it.
	return player.can_use_hands()

func cancel_body_operations() -> void:
	if not player.can_use_hands(): repair.cancel()
	_input_edges = _input_edges.filter(func(edge: Dictionary):
		var target: Node = edge.target.get_ref() if edge.target else null
		return is_instance_valid(target) and _can_interact(target))
	if is_instance_valid(_e_target) and not _can_interact(_e_target):
		_e_target = null
		_e_time = 0.0
		_e_done = true
	var needed_hands := 2 if (is_instance_valid(_f_target) and _f_target is Item and _f_target.is_large) or player.inventory.active_item().get("is_large", false) else 1
	if not player.can_use_hands(needed_hands):
		_f_target = null
		_f_time = 0.0
		_f_done = true

func interrupt_field_repair() -> void:
	if not repair.field_active: return
	repair.cancel()
	_repair_release_required = player.controls.pressed("repair")
