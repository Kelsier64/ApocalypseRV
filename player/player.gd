extends CharacterBody3D

const SPEED = 5.0
const SPRINT_SPEED = 8.0
const CHEAT_FLY_SPEED := 12.0
const CHEAT_FLY_FAST_SPEED := 24.0
const CROUCH_SPEED := 2.0
const CROUCH_HEIGHT := 1.05
const CRAWL_ONE_LEG_SPEED := 0.8
const CRAWL_NO_LEGS_SPEED := 0.55
const CRAWL_ONE_ARM_SPEED := 0.35
const CRAWL_RADIUS := 0.24
const CRAWL_ONE_LEG_LENGTH := 1.4
const CRAWL_NO_LEGS_LENGTH := 0.95
const JUMP_VELOCITY = 4.5
const BACKPEDAL_SPEED_SCALE := 0.7
## Landings are judged by the free-fall height that gives the same impact speed.
const FALL_SAFE_HEIGHT := 3.0
const FALL_FATAL_HEIGHT := 10.0
const MAX_STAMINA = 100.0
const SPRINT_STAMINA_PER_SECOND = 20.0
var sprinting := false
## Driving a ground anchor, which carries far in the open.
var hammering := false
const JUMP_STAMINA_COST = 15.0
const STAMINA_RECOVERY_PER_SECOND = 18.0
const SAN_STAMINA_RECOVERY_THRESHOLD = 50.0
const STAMINA_RECOVERY_DELAY = 1.0
const STAMINA_EXHAUSTION_RECOVERY = 20.0
const MOUSE_SENSITIVITY = 0.002
const CLIMB_VERTICAL_SPEED = 1.6
const LADDER_TRANSITION_SPEED = 1.4
const LADDER_ENTRY_FACING_DOT = 0.8
const CLIMB_SIDE_SPEED = 1.2
const CLIMB_MAX_RV_ANGULAR_SPEED = 2.4
const CLIMB_MAX_FRAME_DELTA = 1.5
const CLIMB_REENTER_COOLDOWN = 0.2
const CLIMB_DEBUG_LOG_ABORTS = false

@onready var camera = $Camera3D
@onready var game_settings = get_node("/root/GameSettings")

# Allocate helper nodes when _ready() can parent them, so a script swapped in
# before _ready() never abandons loose nodes.
const InjuryEffects := preload("res://player/player_injury_effects.gd")
@onready var san_effects := PlayerSanEffects.new()
@onready var injury_effects := InjuryEffects.new()
@onready var recovery := preload("res://player/body_recovery.gd").new()
@onready var drowning := preload("res://player/player_drowning.gd").new()
@onready var weapon: PlayerWeapon = preload("res://player/player_weapon.gd").new()

# Get the gravity from the project settings to be synced with RigidBody nodes.
var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

const MAX_SLOTS = PlayerInventory.MAX_SLOTS
var inventory := PlayerInventory.new()
## Set a RemoteControls before the body enters the tree to make it a teammate's.
var controls := PlayerControls.new()
## Co-op, see docs/plans/coop.md. peer is whose body this is. A puppet is moved by its owner's machine.
## A mirrored body shows what the host says about health, items and seats, and changes none of it here.
const NET_CALLS: Array[StringName] = [&"suffer"]
var peer := 0
var puppet := false
var mirrored := false
var host_holds := false ## Guest: the host is moving this body, as in a grab.
var _remote_grounded := false
## Set by the title or dispatch demo for this run. Direct scenes keep inventory.
var drop_backpack_on_death := false
var survival := PlayerSurvival.new()
var sleep := PlayerSleep.new()
var sitting := PlayerSitting.new()
var sanity := PlayerSanity.new()
var navigation := PlayerNavigation.new()
var consumables := PlayerConsumables.new()
var body_state := PlayerBodyState.new()
var standing_collision_shape: Shape3D
var standing_collision_transform := Transform3D.IDENTITY
var placement := EquipmentPlacement.new()
var held_item_node: Node3D = null
var _flashlight_display_signature := ""
# An early recycler handoff is still the same player death, not another corpse.
var _death_corpse_released := false
var _remote_eyes_closed := false
var _copper_death := false

@export_group("Debug")
@export var debug_climb_messages: bool = false
@export var debug_climb_message_interval: float = 0.35

# UI State
var in_ui_mode: bool = false
var _ui_freezes_movement := false
var settings_open: bool = false
# Closing settings waits for held controls to be released before gameplay resumes.
const SETTINGS_GAMEPLAY_KEYS = [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT, KEY_CTRL, KEY_SPACE, KEY_E, KEY_F, KEY_H, KEY_B, KEY_L, KEY_X, KEY_R, KEY_T, KEY_Q, KEY_V, KEY_G, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
const SETTINGS_GAMEPLAY_ACTIONS = [&"move_forward", &"move_back", &"move_left", &"move_right", &"sprint", &"crouch", &"jump", &"interact", &"place_equipment", &"use_held_item", &"drop_item", &"repair", &"toggle_placement_mode", &"weapon_fire", &"weapon_reload", &"hotbar_1", &"hotbar_2", &"hotbar_3", &"hotbar_4", &"hotbar_5", &"hotbar_6"]
var _settings_release_keys: Array[int] = []
var _settings_release_buttons: Array[int] = []
var _settings_release_actions: Array[StringName] = []

# Top-level mode. The individual flags (in_ui_mode, placement state,
# seated_in, is_player_dead) remain the storage, but every transition must go
# through the enter_/exit_ helpers below so exclusivity is enforced in one
# place instead of ad-hoc at each call site.
signal grab_started
signal body_state_changed
signal item_acquired(identity: String, scene_path: String)
signal item_unmounted(identity: String, rv_id: String)
var grab_control: Node
var _execution_crush_in_progress := false
var death_cause := "" ## What the network files for the last death.
var _blamed := ""
var _blamed_at := -1
const HARM_NAMES := {InjuryEffects.Cause.IMPACT: "injuries", InjuryEffects.Cause.CRASH: "rv", InjuryEffects.Cause.BLAST: "explosion", InjuryEffects.Cause.STARVATION: "hunger"}
var ragdoll_control: Node
var death_velocity := Vector3.ZERO
enum DeathReason { ORDINARY, DROWNING, SCRAPPER, OVERPRINT }
enum PlayerMode { NORMAL, PLACING, UI, SEATED, DEAD, GRABBED, RESTING }
var seated_in: Node3D = null

# Locomotion
enum LocomotionState { NORMAL, CLIMBING, FLYING }
var locomotion_state: LocomotionState = LocomotionState.NORMAL
var active_climb_rv: Node3D = null
var active_climb_ladder: RVLadder = null
enum LadderTransition { NONE, ENTRY, LANDING, TOP }
var ladder_transition := LadderTransition.NONE
var ladder_top_input_ready := false
var ladder_transition_direction := 0.0
var ladder_transition_points: Array[Vector3] = []
var ladder_landing_support: Node3D
var ladder_landing_at_top := false
var ladder_landed := false
var previous_climb_ladder_transform := Transform3D.IDENTITY
var previous_climb_rv_transform: Transform3D = Transform3D.IDENTITY
var active_wall_normal: Vector3 = Vector3.ZERO
var climb_carrier_velocity := Vector3.ZERO
var released_carrier_velocity := Vector3.ZERO
var _seat_exit_velocity_has_carrier := false
var rv_support := RVSupport.new()
var _departure_rv: Chassis
var _departure_profile: RVHandlingProfile
var _departure_hit := false
var _departure_stagger_remaining := 0.0
var _crash_source_id := 0
var _crash_event := 0
var climb_contact_grace_remaining: float = 0.0
var climb_reenter_cooldown_remaining: float = 0.0
var crawl_transition_remaining: float = 0.0
var crouching := false
var debug_climb_last_log_time_by_tag: Dictionary = {}

# Health System
var max_player_health: float = 100.0
var current_player_health: float = 100.0
var damage_cooldown: float = 0.0
var is_player_dead: bool = false
## Run-local body protection. Release both sides of an existing hold immediately.
var god_mode := false:
	set(value):
		god_mode = value
		if value and is_grabbed(): grab_control.end("god_mode")

# Stamina is spent only by normal movement, not RV climbing or driving.
var current_stamina: float = MAX_STAMINA
var stamina_recovery_delay_remaining: float = 0.0
var stamina_exhausted: bool = false
# Running dry ends the sprint: a held key must not restart it on recovery.
var _sprint_release_required := false
var body_audio := preload("res://player/body_audio.gd").new()
var footsteps := preload("res://player/player_footsteps.gd").new()

@onready var inventory_ui = $InventoryUI
@onready var health_bar = $HealthBarUI
@onready var interaction = $Camera3D/InteractRay
@onready var body_collision_shape = $CollisionShape3D
@onready var climb_wall_probe = $ClimbWallProbe
@onready var climb_upward_probe = $ClimbUpwardProbe

func add_prop_item(item: Item, path: String) -> bool:
	# Validate every refusal before detaching supports or stopping services.
	if not can_use_hands(2 if item.is_large else 1) or not inventory.can_add_item(item.is_large): return false
	if not item.can_pickup(self): return false
	if not ItemState.valid(path, item.capture_item_state()): return false
	var mounted_rv := item.get_connected_rv() if item.is_fixed else null
	var mounted_rv_id: String = mounted_rv.persistent_id if mounted_rv != null else ""
	item.prepare_pickup()
	if path == DisposableLight.FLARE and item.enabled:
		item.hide()
		item.queue_free()
		return true
	var success := add_item(item.item_name, item.is_large, path, item.capture_item_state())
	if success:
		get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/pickup.tres"), self, camera.position)
		item_acquired.emit(item.persistent_id, path)
		if not mounted_rv_id.is_empty(): item_unmounted.emit(item.persistent_id, mounted_rv_id)
	return success

func add_item(item_name: String, is_large: bool, scene_path: String, state: Dictionary = {}) -> bool:
	if not inventory.can_add_item(is_large): return false
	var canonical := _create_granted_item_state(scene_path, state)
	if canonical.is_empty(): return false
	var previous_slot := inventory.active_slot
	var added_slot := inventory.first_free_slot()
	if not inventory.add_item(item_name, is_large, scene_path, canonical):
		return false
	_abort_climb_if_holding_large_item()
	if inventory.active_slot != previous_slot:
		_set_flashlight_off_at(previous_slot)
	_update_inventory_display()
	if inventory.active_slot == added_slot:
		_equip_active_slot()
	return true

func _create_granted_item_state(scene_path: String, state: Dictionary) -> Dictionary:
	# This boundary creates newly granted Items, never repairs saved records.
	if state.has("pistol") and (scene_path != PistolRules.PISTOL_SCENE or not ItemState.valid_rounds(state.pistol, "loaded_rounds", 0, PistolRules.MAGAZINE_CAPACITY)): return {}
	if state.has("ammo") and (scene_path != PistolRules.AMMO_SCENE or not ItemState.valid_rounds(state.ammo, "rounds", 1, PistolRules.BOX_CAPACITY)): return {}
	if state.has_all(["id", "condition"]):
		return state.duplicate(true) if ItemState.valid(scene_path, state) else {}
	if state.has("id") and (not state.id is String or state.id.is_empty()): return {}
	if state.has("condition") and (not VehicleSnapshot._number(state.condition) or state.condition < 0 or state.condition > 100): return {}
	var scene := SaveSceneCatalog.resolve(scene_path, "item")
	if scene == null: return {}
	var item := scene.instantiate() as Item
	item.presentation_only = true
	item.visible = false
	var seed := state.duplicate(true)
	if seed.get("battery") is Dictionary:
		if not seed.battery.has("condition"): seed.battery["condition"] = seed.get("condition", 100.0)
		if not seed.battery.has("scene_path"): seed.battery["scene_path"] = scene_path
		if not seed.battery.has("item_data"): seed.battery["item_data"] = {}
		if not VehicleSnapshot.valid_battery(seed.battery):
			item.free()
			return {}
		if (seed.has("id") and seed.id != seed.battery.id) or (seed.has("condition") and not is_equal_approx(float(seed.condition), float(seed.battery.condition))):
			item.free()
			return {}
		if not seed.has("id"): seed["id"] = seed.battery.id
		if not seed.has("condition"): seed["condition"] = seed.battery.condition
	if seed.has("engine") and (not EngineState.valid(seed.engine, false) or (seed.has("id") and seed.id != seed.engine.id)):
		item.free()
		return {}
	item.restore_item_state(seed)
	# Ready initializes authored defaults (for example large battery capacity),
	# while presentation_only prevents service, physics and RV registration.
	add_child(item)
	var canonical := item.capture_item_state()
	item.free()
	return canonical if ItemState.valid(scene_path, canonical) else {}

func _update_inventory_display():
	if inventory_ui and inventory_ui.has_method("update_slots"):
		inventory_ui.update_slots(inventory.items, inventory.active_slot, get_player_mode() == PlayerMode.NORMAL and can_use_hands(), {
			"reload_remaining": weapon.reload_remaining, "reserve": weapon.reserve_rounds(), "can_use": weapon.can_use(),
		}, can_use_hands(2))

func _active_flashlight_state() -> Dictionary:
	var item := inventory.active_item()
	if item.get("scene_path", "") != "res://props/flashlight.tscn": return {}
	return item.get("state", {}).get("flashlight", {})

func _set_flashlight_off_at(index: int) -> void:
	if index < 0 or index >= inventory.items.size(): return
	var item: Dictionary = inventory.items[index]
	if item.get("scene_path", "") != "res://props/flashlight.tscn": return
	var state: Dictionary = item.get("state", {})
	var flashlight: Dictionary = state.get("flashlight", {})
	flashlight["on"] = false
	state["flashlight"] = flashlight
	item["state"] = state
	inventory.items[index] = item

func _toggle_flashlight() -> void:
	if is_gameplay_input_blocked() or get_player_mode() != PlayerMode.NORMAL or not can_use_hands(): return
	if not held_item_node is Flashlight: return
	var item := inventory.active_item()
	if item.get("scene_path", "") != "res://props/flashlight.tscn": return
	var state: Dictionary = item.get("state", {})
	var flashlight: Dictionary = state.get("flashlight", {})
	if float(flashlight.get("charge", 0.0)) <= 0.0: return
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/switch.tres"), self, camera.position)
	flashlight["on"] = not bool(flashlight.get("on", false))
	state["flashlight"] = flashlight
	item["state"] = state
	inventory.items[inventory.active_slot] = item
	_advance_flashlight(0.0)

func _advance_flashlight(delta: float) -> void:
	var flashlight: Dictionary = _active_flashlight_state()
	var mode_allows_light: bool = can_use_hands() and (get_player_mode() == PlayerMode.NORMAL or (get_player_mode() == PlayerMode.GRABBED and grab_control.keep_flashlight))
	var active := mode_allows_light and not flashlight.is_empty() and bool(flashlight.get("on", false)) and float(flashlight.get("charge", 0.0)) > 0.0
	var held := held_item_node as Flashlight
	if held:
		held.switched_on = active
		held.charge = float(flashlight.get("charge", 0.0)) if not flashlight.is_empty() else 0.0
		held.set_held_active(active)
		active = active and (held.get_node_or_null("Beam") as SpotLight3D).is_visible_in_tree()
	else:
		active = false
	if active and delta > 0.0:
		var item := inventory.active_item()
		var state: Dictionary = item.get("state", {})
		flashlight["charge"] = maxf(0.0, float(flashlight.charge) - delta * Flashlight.FULL_CHARGE / Flashlight.DRAIN_SECONDS)
		if flashlight.charge <= 0.0:
			flashlight["on"] = false
			held.switched_on = false
			held.set_held_active(false)
		state["flashlight"] = flashlight
		item["state"] = state
		inventory.items[inventory.active_slot] = item
	var signature := "%s:%d:%d" % [get_player_mode() == PlayerMode.NORMAL, ceili(float(flashlight.get("charge", 0.0))), int(bool(flashlight.get("on", false)))] if not flashlight.is_empty() else ""
	if signature != _flashlight_display_signature:
		_flashlight_display_signature = signature
		_update_inventory_display()

func _is_large_slot(index: int) -> bool:
	return index >= 0 and index < inventory.items.size() and inventory.items[index].get("is_large", false)

func _set_active_slot(index: int) -> void:
	if is_grabbed() or is_gameplay_input_blocked() or is_placing_equipment(): return
	if seated_in != null and _is_large_slot(index): return
	var previous := inventory.active_slot
	# A now unusable large item stays in the bag but must not lock slot selection.
	var changed := false
	if not can_use_hands(2) and inventory.active_item().get("is_large", false):
		changed = index >= 0 and index < MAX_SLOTS and index != previous
		if changed: inventory.active_slot = index
	else:
		changed = inventory.select_slot(index)
	if changed:
		if previous < inventory.items.size() or index < inventory.items.size():
			get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/swap.tres"), self, camera.position)
		consumables.cancel()
		interaction.interrupt_field_repair()
		_abort_climb_if_holding_large_item()
		_set_flashlight_off_at(previous)
		_update_inventory_display()
		_equip_active_slot()
		_advance_flashlight(0.0)

func _equip_active_slot():
	weapon.cancel_actions()
	if inventory.discard_stowed_flares(): _update_inventory_display()
	var hand_marker = get_node_or_null("HandMarker")
	if not hand_marker:
		hand_marker = Marker3D.new()
		hand_marker.name = "HandMarker"
		# Carry owns the hold pose. Camera input must not move the item between
		# skeleton solves; actor motion still carries the whole hand/item pair.
		hand_marker.position = camera.position + Vector3(0.5, -0.5, -0.8)
		add_child(hand_marker)
		
	if is_instance_valid(held_item_node):
		held_item_node.hide()
		held_item_node.queue_free()
		held_item_node = null
	var item_data := inventory.active_item()
	if not can_use_hands(2 if item_data.get("is_large", false) else 1): return
		
	if not item_data.is_empty():
		var scene: PackedScene = load(item_data["scene_path"])
		if scene:
			held_item_node = scene.instantiate()
			held_item_node.hide()
			if held_item_node is Item: held_item_node.presentation_only = true
			_restore_prop_state(held_item_node, item_data)
			if held_item_node.has_method("set_held"): held_item_node.set_held(true)
			# Disable physics so it's just visual while held
			if held_item_node is RigidBody3D:
				held_item_node.freeze = true
				held_item_node.collision_layer = 0
				held_item_node.collision_mask = 0
				
			hand_marker.add_child(held_item_node)
			
			# Apply visual holding offsets if it's our new Item class
			if held_item_node is Item:
				held_item_node.position = held_item_node.hold_position
				held_item_node.rotation_degrees = held_item_node.hold_rotation
				# Preserve the scene-authored world scale, including model sizing.
				# Held props may obstruct the view; never shrink them to fit.
			else:
				held_item_node.transform = Transform3D.IDENTITY
			# Publish the complete grip synchronously, including the real muzzle
			# for an immediate shot after selecting a pistol.
			get_node("Visuals/Carry").prepare_current_pose()
			get_node("Visuals/FirstPersonCarry").update_view()

func _ready():
	standing_collision_shape = body_collision_shape.shape.duplicate()
	standing_collision_transform = body_collision_shape.transform
	add_child(san_effects)
	add_child(injury_effects)
	add_child(body_audio)
	add_child(recovery)
	add_child(drowning)
	grab_control = preload("res://player/player_grab.gd").new()
	add_child(grab_control)
	grab_started.connect(close_settings)
	grab_started.connect(consumables.cancel)
	grab_started.connect(san_effects.suspend)
	add_child(weapon)
	grab_started.connect(weapon.cancel_actions)
	ragdoll_control = preload("res://player/player_ragdoll.gd").new()
	add_child(ragdoll_control)
	footsteps.name = "Footsteps"
	add_child(footsteps)
	# Frozen RV panels need explicit support motion; avoid applying it twice.
	platform_floor_layers = 0
	controls.capture_mouse()
	controls.take_view(camera)
	_update_inventory_display()
	_equip_active_slot()
	if climb_upward_probe:
		climb_upward_probe.enabled = true
		climb_upward_probe.collision_mask = 0xFFFFFFFF
		climb_upward_probe.collide_with_bodies = true
		climb_upward_probe.collide_with_areas = true
		climb_upward_probe.exclude_parent = true
	_sync_body_collision_to_locomotion()
	add_to_group(Groups.PLAYER)
	current_player_health = max_player_health
	_update_health_bar()
	_update_stamina_bar()
	_update_food_bar()
	_update_san_bar()
	camera.fov = float(game_settings.get_setting(&"walk_fov"))
	game_settings.setting_changed.connect(_on_setting_changed)

func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key == &"walk_fov": camera.fov = float(value) * lerpf(1.0, PistolRules.AIM_FOV_SCALE, weapon.aim_weight)

func can_open_settings() -> bool:
	if in_ui_mode or is_player_dead or is_grabbed(): return false
	var world := get_tree().current_scene
	if world != null:
		var ready: Variant = world.get("play_ready")
		if ready is bool and not ready: return false
		var manager := world.get_node_or_null("PoiInstances")
		if manager != null and manager.get("busy") == true: return false
	var checkpoint := get_node_or_null("/root/Checkpoint")
	return checkpoint == null or checkpoint.get("loading") != true

func set_settings_open(value: bool) -> void:
	if settings_open == value: return
	if value:
		_cancel_drive_direction()
		san_effects.suspend()
		consumables.cancel()
		weapon.cancel_actions()
		cancel_equipment_placement()
	settings_open = value
	if not value:
		_capture_settings_release_latch()
	if interaction != null and interaction.has_method("cancel_input_gestures"):
		interaction.cancel_input_gestures()

func close_settings() -> void:
	var menu := get_node_or_null("SettingsMenu")
	if menu != null and menu.has_method("close_menu"):
		menu.close_menu()
	# Lifecycle callers also clean up programmatic input gates when the menu
	# has already hidden or is not present in a small behavior fixture.
	set_settings_open(false)

func cancel_equipment_placement(user_requested := false) -> void:
	placement.cancel(self, user_requested)
	_advance_flashlight(0.0)

func _capture_settings_release_latch() -> void:
	_settings_release_keys.clear()
	_settings_release_buttons.clear()
	_settings_release_actions.clear()
	for key: int in SETTINGS_GAMEPLAY_KEYS:
		if controls.key_down(key): _settings_release_keys.append(key)
	for button: int in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
		if controls.button_down(button): _settings_release_buttons.append(button)
	for action: StringName in SETTINGS_GAMEPLAY_ACTIONS:
		if controls.pressed(action): _settings_release_actions.append(action)

func is_gameplay_input_blocked() -> bool:
	if settings_open or drowning.active or recovery.waking_in_printed_body or (in_ui_mode and seated_in != null): return true
	for index in range(_settings_release_keys.size() - 1, -1, -1):
		if not controls.key_down(_settings_release_keys[index]): _settings_release_keys.remove_at(index)
	for index in range(_settings_release_buttons.size() - 1, -1, -1):
		if not controls.button_down(_settings_release_buttons[index]): _settings_release_buttons.remove_at(index)
	for index in range(_settings_release_actions.size() - 1, -1, -1):
		if not controls.pressed(_settings_release_actions[index]): _settings_release_actions.remove_at(index)
	return not _settings_release_keys.is_empty() or not _settings_release_buttons.is_empty() or not _settings_release_actions.is_empty()

func is_placing_equipment() -> bool:
	return is_instance_valid(placement.placing_equipment)

func get_active_item_name() -> String:
	if not can_use_hands(2 if inventory.active_item().get("is_large", false) else 1): return ""
	return inventory.active_item().get("name", "")

func consume_active_item() -> void:
	if is_grabbed(): return
	_remove_active_item()

func _remove_active_item() -> void:
	consumables.cancel()
	weapon.cancel_actions()
	_set_flashlight_off_at(inventory.active_slot)
	if inventory.consume_active():
		_abort_climb_if_holding_large_item()
		_update_inventory_display()
		_equip_active_slot()

func get_player_mode() -> PlayerMode:
	if is_player_dead:
		return PlayerMode.DEAD
	if is_grabbed(): return PlayerMode.GRABBED
	if seated_in != null:
		return PlayerMode.SEATED
	if sleep.active() or sitting.active():
		return PlayerMode.RESTING
	if in_ui_mode:
		return PlayerMode.UI
	if is_placing_equipment():
		return PlayerMode.PLACING
	return PlayerMode.NORMAL

## Modes are mutually exclusive: each enter_* helper only succeeds from NORMAL
## and returns whether the transition happened, so callers must not proceed
## with their side of the flow on a refusal.
func enter_equipment_placement(_equip: Node3D = null) -> bool:
	var data := inventory.active_item()
	if is_gameplay_input_blocked() or get_player_mode() != PlayerMode.NORMAL or data.is_empty() or not can_use_hands(2 if data.get("is_large", false) else 1):
		return false
	if locomotion_state == LocomotionState.CLIMBING:
		_abort_climb("Item placement")
	_sync_held_item_state()
	if not placement.begin_from_inventory(self): return false
	consumables.cancel()
	weapon.cancel_actions()
	_advance_flashlight(0.0)
	return true

## World transitions also park the body while the destination loads.
func enter_ui_mode(freeze_movement := false) -> bool:
	close_settings()
	if get_player_mode() != PlayerMode.NORMAL:
		return false
	in_ui_mode = true
	_ui_freezes_movement = freeze_movement
	san_effects.suspend()
	consumables.cancel()
	if is_cheat_flying(): velocity = Vector3.ZERO
	weapon.cancel_actions()
	controls.free_mouse()
	_advance_flashlight(0.0)
	return true

## A menu waits for its keys to come up before play resumes. A world transition
## passes keep_held_input, so walking and looking continue through the door.
func exit_ui_mode(keep_held_input := false) -> void:
	sleep.end(self)
	sitting.end(self)
	if keep_held_input:
		_settings_release_keys.clear()
		_settings_release_buttons.clear()
		_settings_release_actions.clear()
		# The E that opened the door must not count as a new press behind it.
		if interaction != null: interaction.cancel_input_gestures()
	elif in_ui_mode:
		_capture_settings_release_latch()
	in_ui_mode = false
	_ui_freezes_movement = false
	controls.capture_mouse()
	_advance_flashlight(0.0)
	_update_inventory_display()

func complete_world_transition(at: Transform3D) -> void:
	if sleep.active() or sitting.active(): exit_ui_mode()
	sanity.refresh()
	navigation.refresh()
	recovery.reset()
	drowning.reset()
	san_effects.reset()
	injury_effects.reset()
	consumables.cancel()
	weapon.cancel_actions()
	cancel_equipment_placement()
	close_settings()
	grab_control.clear_view_recovery()
	if is_instance_valid(held_item_node) and held_item_node is Flashlight:
		(held_item_node as Flashlight).set_held_active(false)
	if is_grabbed(): grab_control.end("world_transition")
	grab_control.clear_execution_observer()
	var restart_death: bool = is_instance_valid(ragdoll_control) and ragdoll_control.active
	if restart_death or ragdoll_control.following_detached_head: ragdoll_control.stop()
	_exit_climb_to_normal()
	global_transform = at
	velocity = Vector3.ZERO
	locomotion_state = LocomotionState.NORMAL
	active_climb_rv = null
	rv_support.clear()
	released_carrier_velocity = Vector3.ZERO
	_clear_rv_departure()
	climb_carrier_velocity = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	controls.take_view(camera)
	reset_physics_interpolation()
	# Held articulated bodies belong to the destination World3D and grip frame.
	if is_instance_valid(held_item_node) and held_item_node.has_method("set_held"):
		_equip_active_slot()
	if restart_death:
		# A cancelled POI transition may return a dead actor to its home world.
		# Rebind physics at that location instead of keeping the old-space pose.
		death_velocity = Vector3.ZERO
		_begin_death_physics.call_deferred()

func begin_rest(bed: Bed) -> String:
	return sleep.begin(self, bed)

func restore_checkpoint_state(state: Dictionary) -> void:
	consumables.reset_effects()
	crawl_transition_remaining = 0.0
	body_state.restore(state.body)
	crouching = state.crouching and not is_crawling()
	inventory.items.assign(state.items.duplicate(true))
	for item in inventory.items:
		if not item.is_empty(): item.name = ItemNames.from_saved_name(item.name)
	inventory.trim_empty_slots()
	inventory.active_slot = state.slot
	current_player_health = state.health
	survival.restore(state.survival)
	current_stamina = clampf(float(state.stamina), 0.0, MAX_STAMINA)
	stamina_recovery_delay_remaining = 0.0
	stamina_exhausted = state.stamina_exhausted
	complete_world_transition(state.transform)
	_apply_body_capabilities()
	get_node("Visuals/Locomotion").reset_posture()
	# Commit the saved posture before the loaded actor can simulate in its world.
	_apply_body_collision()
	refresh_inventory()
	_update_health_bar()
	_update_stamina_bar()
	_update_food_bar()
	_update_san_bar()
	if current_player_health <= 0.0: _player_die()

## Seat flow: the player owns its own state mutation; the seat only decides
## where the player reappears and which camera takes over.
func enter_seat_mode(seat: Node3D) -> bool:
	if is_gameplay_input_blocked() or get_player_mode() != PlayerMode.NORMAL or not can_drive():
		return false
	weapon.cancel_actions()
	grab_control.clear_view_recovery()
	_exit_climb_to_normal()
	rv_support.clear()
	_clear_rv_departure()
	velocity = Vector3.ZERO
	released_carrier_velocity = Vector3.ZERO
	seated_in = seat
	consumables.cancel()
	crouching = false
	_apply_body_collision()
	_advance_flashlight(0.0)
	global_transform = seat.global_transform.orthonormalized()
	set_process_unhandled_input(false)
	body_collision_shape.disabled = true
	visible = true
	return true

func exit_seat_mode(exit_position: Vector3, leaves_rv: bool = false) -> void:
	if is_grabbed(): grab_control.end("seat_lost")
	grab_control.clear_view_recovery()
	if seated_in == null:
		return
	var rv := _find_rv_ancestor(seated_in)
	velocity = ClimbMath.point_velocity(rv, exit_position)
	if leaves_rv and rv is Chassis:
		velocity = _rv_point_velocity(rv, exit_position)
		_begin_rv_departure(rv, velocity)
	released_carrier_velocity = velocity
	_seat_exit_velocity_has_carrier = true
	seated_in = null
	# The exit press belongs to the seat, even if the ray now hits a cab control.
	if interaction != null: interaction.cancel_input_gestures()
	_advance_flashlight(0.0)
	set_physics_process(true)
	set_process_unhandled_input(true)
	body_collision_shape.disabled = false
	visible = true
	global_position = exit_position
	global_rotation = Vector3(0, global_rotation.y, 0)
	controls.take_view(camera)

func drop_item():
	consumables.cancel()
	if is_grabbed() or is_gameplay_input_blocked(): return
	if is_placing_equipment(): cancel_equipment_placement()
	if inventory.active_item().is_empty(): return
	weapon.cancel_actions()
	_sync_held_item_state()
	var item_data := inventory.active_item()
	var held_frame := held_item_node.global_transform if is_instance_valid(held_item_node) else Transform3D.IDENTITY
	var dropping_held_item := is_instance_valid(held_item_node)
	var dropping_corpse := dropping_held_item and held_item_node is CorpseProp
	var scene: PackedScene = load(item_data["scene_path"])
	if scene == null: return
	# Restore the world prop only after finalizing the carried light state.
	_set_flashlight_off_at(inventory.active_slot)
	if interaction.put_held_item():
		inventory.drop_active()
		refresh_inventory()
		return
	var dropped_item = scene.instantiate()
	_restore_prop_state(dropped_item, item_data)
	var drop_transform := global_transform
	drop_transform.origin -= transform.basis.z * 1.5
	drop_transform.origin.y += 1.0
	if dropping_held_item: drop_transform = held_frame
	var toss_direction := -transform.basis.z
	if dropped_item is OilBarrel:
		var release: Dictionary = dropped_item.find_release_pose(self, drop_transform)
		if release.is_empty():
			dropped_item.free()
			return
		drop_transform = release.transform
		toss_direction = release.get("direction", toss_direction)
	# Keep the original 3 m/s toss; heavy cargo also carries its release frame's motion.
	var toss := toss_direction * 3.0
	if dropped_item is OilBarrel or dropping_corpse: toss += _barrel_release_velocity(drop_transform.origin)
	_spawn_dropped_item(dropped_item, drop_transform, toss, WorldEntities.get_container(self))
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/release.tres"), self, camera.position)
	inventory.drop_active()
	refresh_inventory()

func _spawn_dropped_item(prop: Node3D, pose: Transform3D, motion: Vector3, parent: Node3D) -> void:
	prop.transform = parent.global_transform.affine_inverse() * pose
	parent.add_child(prop)
	prop.reset_physics_interpolation()
	if prop is Item: prop.listen_for_contacts()
	if prop is RigidBody3D: prop.linear_velocity = motion
	var indoor_noise := IndoorNoise.at(prop)
	if indoor_noise != null:
		indoor_noise.emit_noise(pose.origin, indoor_noise.rules.dropped_item_loudness)

func _barrel_release_velocity(point: Vector3) -> Vector3:
	if is_instance_valid(seated_in): return ClimbMath.point_velocity(_find_rv_ancestor(seated_in), point)
	if is_instance_valid(rv_support.rv): return velocity + ClimbMath.point_velocity(rv_support.rv, point)
	# Seat exit supplies full world velocity until normal movement resumes.
	if _seat_exit_velocity_has_carrier: return velocity
	# Normal movement already includes inherited vertical speed after leaving
	# a carrier; only its horizontal component is stored separately.
	return velocity + Vector3(released_carrier_velocity.x, 0, released_carrier_velocity.z)

func _sync_held_item_state() -> void:
	# Articulated corpses evolve while carried. Flashlight charge and pistol
	# rounds belong to inventory, rather than being overwritten by previews.
	if held_item_node is CorpseProp and not inventory.active_item().is_empty():
		inventory.items[inventory.active_slot]["state"] = held_item_node.capture_item_state()

func _restore_prop_state(node: Node, data: Dictionary) -> void:
	if node is Item:
		node.item_name = data["name"]
		node.is_large = data["is_large"]
		node.restore_item_state(data.get("state", {}))

func _activate_disposable_light(held: DisposableLight) -> void:
	if not held.is_visible_in_tree() or held.activation_hint().is_empty(): return
	var state: Dictionary = inventory.active_item().state
	state.enabled = true
	held.show_record(state)
	var cue := preload("res://assets/audio/events/actions/ignite.tres") if held.scene_file_path == DisposableLight.FLARE else preload("res://assets/audio/events/actions/snap.tres")
	get_node("/root/Sfx").play(cue, self, camera.position)

func _advance_disposable_lights(delta: float) -> void:
	for item in inventory.items:
		DisposableLight.advance_record(item, delta)
	var active := inventory.active_item()
	if DisposableLight.lit_flare(active) and active.state.condition <= 0.0:
		if is_placing_equipment(): cancel_equipment_placement()
		_remove_active_item()
		return
	var held := held_item_node as DisposableLight
	if held != null and active.get("state", {}).get("id") == held.persistent_id:
		held.show_record(active.state)

## Standing on something, also for a body that never runs its own move_and_slide here.
func grounded() -> bool: return _remote_grounded if puppet else is_on_floor()

## True while the world, not the player, decides where this body is.
func held_by_host() -> bool:
	return host_holds or is_player_dead or is_instance_valid(seated_in) or is_grabbed() or is_executing() or sleep.active() or sitting.active()

## False when presses at this machine go to the host instead.
func acts_on_keys() -> bool: return controls.is_local() and not mirrored

func show_remote_look(look: Vector2) -> void:
	Players.view_of(self).rotation = Vector3(look.x, look.y if is_instance_valid(seated_in) else 0.0, 0.0)

func eyes_closed() -> bool:
	return san_effects.eyes_closed() if controls.is_local() else _remote_eyes_closed

func show_remote_pose(pose: CoopBodies.Pose, weight: float, look_before: Vector2) -> void:
	_remote_eyes_closed = pose.eyes_closed
	_remote_grounded = pose.flags & CoopBodies.Flag.GROUNDED != 0
	sprinting = pose.flags & CoopBodies.Flag.SPRINTING != 0
	current_stamina = pose.stamina
	var crouched := pose.flags & CoopBodies.Flag.CROUCHING != 0
	if crouching != crouched:
		crouching = crouched
		_apply_body_collision()
	locomotion_state = pose.mode as LocomotionState
	active_climb_rv = null
	active_climb_ladder = null
	if locomotion_state == LocomotionState.CLIMBING:
		active_climb_rv = Coop.session.bodies.rv()
		active_wall_normal = pose.wall
		ladder_transition = pose.ladder as LadderTransition
		ladder_transition_direction = pose.direction
		ladder_landed = pose.flags & CoopBodies.Flag.LANDED != 0
		ladder_landing_at_top = pose.flags & CoopBodies.Flag.LANDING_TOP != 0
		if pose.flags & CoopBodies.Flag.LADDER: active_climb_ladder = _nearest_ladder(active_climb_rv)
		rv_support.clear()
	elif pose.frame == CoopBodies.CABIN: rv_support.capture(self)
	else: rv_support.clear()
	_sync_body_collision_to_locomotion()
	if not is_grabbed(): show_remote_look(look_before.lerp(pose.look, weight))

func _nearest_ladder(vehicle: Node3D) -> RVLadder:
	var found: RVLadder = null
	if vehicle == null: return null
	for ladder: RVLadder in vehicle.find_children("*", "RVLadder", true, false):
		if found == null or ladder.global_position.distance_squared_to(global_position) < found.global_position.distance_squared_to(global_position): found = ladder
	return found

## What every other machine has to know about this player. The body's pose travels on its own.
func net_state() -> Dictionary:
	return {"health": current_player_health, "hunger": snappedf(survival.hunger, 0.5), "san": snappedf(survival.san, 0.5), "god": god_mode,
		"items": inventory.items, "slot": inventory.active_slot, "body": body_state.capture(),
		"seat": Coop.session.state.ref(seated_in), "dead": is_player_dead, "copper": is_player_dead and _copper_death,
		"crouched": is_player_dead or crouching, "death": recovery.shared()}

func apply_net_state(state: Dictionary) -> void:
	if state.has("dead") and state.dead != is_player_dead:
		if state.dead:
			_copper_death = state.get("copper", false)
			_death_corpse_released = _copper_death
			if _copper_death: CopperCast.leave(self)
			_show_death(state.get("death", []))
		else: _show_wake(state.get("crouched", false))
	if state.has("death"): recovery.show_shared(state.death)
	if state.has("health"):
		current_player_health = state.health
		_update_health_bar()
	if state.has("hunger"):
		survival.hunger = state.hunger
		_update_food_bar()
	if state.has("san"):
		survival.san = state.san
		_update_san_bar()
	if state.has("god"): god_mode = state.god
	if state.has("body") and state.body != body_state.capture():
		body_state.restore(state.body)
		_apply_body_capabilities()
	if state.has("items") or state.has("slot"):
		if state.has("items"): inventory.items.assign(state["items"])
		if state.has("slot"): inventory.active_slot = state.slot
		refresh_inventory()
	if state.has("seat"): _show_seat(Coop.session.state.resolve(state.seat))

## Guest: the same death, without its consequences. The host has dealt with the backpack and the print.
func _show_death(record: Array) -> void:
	san_effects.reset()
	injury_effects.reset()
	consumables.cancel()
	weapon.cancel_actions()
	drowning.reset()
	close_settings()
	grab_control.clear_view_recovery()
	death_velocity = velocity
	if is_instance_valid(seated_in): _show_seat(null)
	if locomotion_state == LocomotionState.CLIMBING: death_velocity = climb_carrier_velocity
	elif is_instance_valid(rv_support.rv): death_velocity += rv_support.carrier_velocity
	_exit_climb_to_normal()
	is_player_dead = true
	rv_support.clear()
	_clear_rv_departure()
	released_carrier_velocity = Vector3.ZERO
	velocity = Vector3.ZERO
	exit_ui_mode()
	if is_instance_valid(held_item_node): held_item_node.hide()
	recovery.begin()
	if not record.is_empty() and float(record[4]) == 0.0: recovery._set_shade(1.0 if float(record[5]) == 0.0 else 0.0)
	_begin_death_physics.call_deferred()

func _show_wake(crouched: bool) -> void:
	recovery.reset()
	ragdoll_control.stop()
	_finish_respawn(crouched)

func _show_seat(seat: Node3D) -> void:
	if seat == seated_in: return
	if is_instance_valid(seated_in):
		seated_in.show_driver(null)
		if interaction != null: interaction.cancel_input_gestures()
		controls.take_view(camera)
	seated_in = seat
	if seat != null:
		_exit_climb_to_normal()
		rv_support.clear()
		_clear_rv_departure()
		velocity = Vector3.ZERO
		released_carrier_velocity = Vector3.ZERO
		crouching = false
		seat.show_driver(self)
		controls.take_view(seat.seat_camera)
	_apply_body_collision()
	body_collision_shape.disabled = seat != null

## Harm a guest's own movement met, such as a fall. The host decides what it does.
func suffer(amount: float, cause: int, source: String) -> void:
	if Coop.session.state.asking() != self: return
	blame(source)
	take_damage(amount, cause as InjuryEffects.Cause)

## Guest: what the host answered to a press.
func show_notice(message: String) -> void: interaction._show_recovery_result(message)

## Host: this player's machine is gone. What they carried stays.
func leave_run() -> void:
	if is_instance_valid(seated_in): seated_in.exit_seat(true)
	if is_grabbed(): grab_control.end("left")
	while is_inside_tree() and inventory.item_count() > 0:
		for slot in inventory.items.size():
			if not inventory.items[slot].is_empty():
				inventory.active_slot = slot
				break
		var count := inventory.item_count()
		drop_item()
		if inventory.item_count() == count: break

func _enter_tree() -> void:
	if not controls.is_local() and not get_tree().node_added.is_connected(_hide_remote_screen):
		get_tree().node_added.connect(_hide_remote_screen)

func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_hide_remote_screen): get_tree().node_added.disconnect(_hide_remote_screen)

## A teammate has no screen here. Their HUD keeps its state, but it is never seen or clicked.
func _hide_remote_screen(node: Node) -> void:
	if not (node is CanvasLayer or node is Control) or not is_ancestor_of(node): return
	if node is CanvasLayer:
		HUDVisibility.silence.call_deferred(node)
		return
	node.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	node.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED

## A teammate's key press, through the handlers a local one reaches. Look and menus stay on their machine.
func feed_input(event: InputEvent) -> void:
	recovery.take_input(event)
	if grab_control.take_input(event): return
	consumables.handle_input(self, event)
	if is_instance_valid(seated_in): seated_in.take_input(event)
	else: take_input(event)
	interaction.take_input(event)

func _input(event: InputEvent) -> void:
	if not acts_on_keys(): return
	consumables.handle_input(self, event)
	if event is InputEventKey and event.keycode == KEY_F12 and event.pressed and not event.echo:
		HUDVisibility.toggle(get_tree())
		get_viewport().set_input_as_handled()

func _unhandled_input(event):
	if controls.is_local(): take_input(event)

func take_input(event: InputEvent) -> void:
	if sleep.active():
		sleep.handle_input(self, event)
		return
	if sitting.active():
		sitting.handle_input(self, event)
		return
	if not mirrored: weapon.handle_input(event)
	if in_ui_mode or is_player_dead or is_grabbed() or is_gameplay_input_blocked(): return
	if not mirrored and event.is_action_pressed("use_held_item") and held_item_node is SurveyTablet and get_player_mode() == PlayerMode.NORMAL:
		if held_item_node.open_panel(self): get_viewport().set_input_as_handled()
		return
	if not mirrored and event.is_action_pressed("use_held_item") and get_player_mode() == PlayerMode.NORMAL:
		if held_item_node is Flashlight:
			_toggle_flashlight()
			get_viewport().set_input_as_handled()
			return
		if held_item_node is DisposableLight:
			_activate_disposable_light(held_item_node)
			get_viewport().set_input_as_handled()
			return
		if (held_item_node is TrainingTerminal or held_item_node is FieldTerminal) and read_held_terminal() != null:
			get_viewport().set_input_as_handled()
			return
	
	if event is InputEventMouseMotion and controls.mouse_captured():
		# Rotate horizontal (body) normally
		var sensitivity := look_sensitivity()
		var y_direction := -1.0 if bool(game_settings.get_setting(&"invert_y")) else 1.0
		rotate_y(-event.relative.x * sensitivity)
		# Rotate vertical (camera)
		camera.rotate_x(-event.relative.y * sensitivity * y_direction)
		# Clamp vertical rotation to avoid flipping backward
		camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
	
	if mirrored: return # The session sends every press to the host.
	handle_hotbar_input(event)

	if event.is_action_pressed("drop_item"):
		drop_item()

	placement.handle_input(self, event)

func handle_hotbar_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.is_pressed() and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var direction := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		var index := posmod(inventory.active_slot + direction, MAX_SLOTS)
		if seated_in != null and _is_large_slot(index):
			# The bag can contain at most one two-hand item.
			index = posmod(index + direction, MAX_SLOTS)
		_set_active_slot(index)
		return true
	for slot in range(MAX_SLOTS):
		if event.is_action_pressed("hotbar_%d" % (slot + 1)):
			_set_active_slot(slot)
			return true
	return false

func read_held_terminal() -> Node:
	return load("res://equipment/training_terminal_reader.gd").open(self)

## Capability gate shared by the real ladder entry and behavior tests.
func _can_use_ladder() -> bool:
	return not is_crawling() and not is_crouching() and can_use_hands(2) and not inventory.is_holding_large_item()

func _abort_climb_if_holding_large_item() -> bool:
	if not inventory.is_holding_large_item() or locomotion_state != LocomotionState.CLIMBING:
		return false
	# Preserve the carrier velocity and collision cleanup of every other detach.
	_abort_climb("carrying large item")
	return true

func _should_disable_body_collision_for_locomotion(_state: int) -> bool:
	return seated_in != null or is_player_dead or is_cheat_flying()

func is_cheat_flying() -> bool:
	return locomotion_state == LocomotionState.FLYING

func set_cheat_flying(enabled: bool) -> bool:
	if get_player_mode() not in [PlayerMode.NORMAL, PlayerMode.UI]: return false
	if enabled == is_cheat_flying(): return true
	# Flight can pass through geometry; only restore solid movement in free space.
	if not enabled:
		_apply_body_collision()
		if not _cheat_flight_exit_clear(): return false
	weapon.cancel_actions()
	_exit_climb_to_normal()
	rv_support.clear()
	velocity = Vector3.ZERO
	released_carrier_velocity = Vector3.ZERO
	_clear_rv_departure()
	_seat_exit_velocity_has_carrier = false
	if enabled:
		locomotion_state = LocomotionState.FLYING
		crouching = false
	_apply_body_collision()
	return true

func _cheat_flight_exit_clear() -> bool:
	# Use the resumed posture, including a crawling survivor's horizontal capsule.
	var capsule := body_collision_shape.shape.duplicate() as CapsuleShape3D
	if capsule == null: return false
	capsule.radius = maxf(.01, capsule.radius - .005)
	capsule.height = maxf(capsule.radius * 2, capsule.height - .01)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = global_transform * body_collision_shape.transform
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _process_cheat_flight(delta: float) -> void:
	var direction := Vector3.ZERO
	if not is_gameplay_input_blocked():
		var input_dir := controls.direction()
		direction = camera.global_basis * Vector3(input_dir.x, 0, input_dir.y)
		if controls.pressed("jump"): direction += Vector3.UP
		if controls.pressed("crouch"): direction += Vector3.DOWN
	var speed := CHEAT_FLY_FAST_SPEED if controls.pressed("sprint") else CHEAT_FLY_SPEED
	velocity = direction.limit_length() * speed
	global_position += velocity * delta

func _sync_body_collision_to_locomotion() -> void:
	if body_collision_shape == null:
		return
	if is_player_dead:
		body_collision_shape.set_deferred("disabled", true)
		return
	body_collision_shape.disabled = _should_disable_body_collision_for_locomotion(int(locomotion_state))

func _debug_v3(v: Vector3) -> String:
	return ClimbMath.format_v3(v)

func _debug_node_name(node: Node) -> String:
	return ClimbMath.format_node_name(node)

func _debug_climb_side_label(rv: Node3D, wall_normal: Vector3) -> String:
	return ClimbMath.climb_side_label(rv, wall_normal)

func _debug_climb_log(tag: String, message: String, force: bool = false) -> void:
	if not debug_climb_messages:
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if not force:
		var last: float = float(debug_climb_last_log_time_by_tag.get(tag, -INF))
		if now - last < maxf(0.01, debug_climb_message_interval):
			return
	debug_climb_last_log_time_by_tag[tag] = now
	print("[CLIMB_DEBUG][player][", tag, "] ", message)

func _move_with_climb_collision(step: Vector3) -> KinematicCollision3D:
	if step.length_squared() <= 0.0000001:
		return null
	return move_and_collide(step)

func _find_rv_ancestor(node: Node) -> Node3D:
	return ClimbMath.find_rv_ancestor(node)

func _can_sprint(moving: bool) -> bool:
	return moving and not is_gameplay_input_blocked() and not is_crawling() and not is_crouching() and not is_grabbed() and get_player_mode() == PlayerMode.NORMAL \
		and survival.hunger > 20.0 and not stamina_exhausted and current_stamina > 0.0 and not _sprint_release_required and controls.pressed("sprint")

func _spend_stamina(amount: float) -> bool:
	if current_stamina < amount:
		return false
	current_stamina = maxf(0.0, current_stamina - amount)
	stamina_recovery_delay_remaining = STAMINA_RECOVERY_DELAY
	if current_stamina <= 0.0:
		stamina_exhausted = true
		_sprint_release_required = true
	_update_stamina_bar()
	return true

func _update_stamina(delta: float, sprinting: bool) -> void:
	var recovery_time := consumables.stamina_recovery_time(self, delta)
	if sprinting:
		_spend_stamina(minf(current_stamina, SPRINT_STAMINA_PER_SECOND * delta))
		return
	if stamina_recovery_delay_remaining > 0.0:
		stamina_recovery_delay_remaining = maxf(0.0, stamina_recovery_delay_remaining - delta)
		return
	if current_stamina < MAX_STAMINA:
		var hunger_multiplier := 1.0 if survival.hunger >= 40.0 else 0.5
		var san_deficit := maxf(0.0, SAN_STAMINA_RECOVERY_THRESHOLD - survival.san)
		var san_multiplier := lerpf(0.25, 1.0, 25.0 / (25.0 + san_deficit))
		var recovery_rate := STAMINA_RECOVERY_PER_SECOND * hunger_multiplier * san_multiplier * sitting.stamina_factor()
		current_stamina = minf(MAX_STAMINA, current_stamina + recovery_rate * recovery_time)
		if stamina_exhausted and current_stamina >= STAMINA_EXHAUSTION_RECOVERY:
			stamina_exhausted = false
		_update_stamina_bar()

func _update_stamina_bar() -> void:
	if health_bar and health_bar.has_method("set_stamina"):
		health_bar.set_stamina(current_stamina, MAX_STAMINA)

func _process_normal_movement(delta: float) -> void:
	_seat_exit_velocity_has_carrier = false
	_departure_stagger_remaining = maxf(0.0, _departure_stagger_remaining - delta)
	var input_allowed := not in_ui_mode and not is_gameplay_input_blocked() and not is_grabbed() and _departure_stagger_remaining == 0.0
	var carrier := rv_support.rv as Chassis
	var had_support := is_instance_valid(rv_support.rv)
	var last_support_velocity := rv_support.carrier_velocity
	var was_supported := rv_support.follow(self, delta)
	var support_velocity := rv_support.carrier_velocity
	if had_support and not was_supported:
		released_carrier_velocity = last_support_velocity
		velocity.y += last_support_velocity.y
	if is_on_floor() and _departure_profile == null and not (had_support and not was_supported):
		released_carrier_velocity = Vector3.ZERO
	if not is_on_floor() or _departure_profile != null:
		velocity.y -= gravity * delta

	if input_allowed and not is_crawling() and not is_crouching() and not grab_control.jump_release_required and controls.just_pressed("jump") and is_on_floor() and _spend_stamina(JUMP_STAMINA_COST):
		footsteps.step()
		velocity.y = JUMP_VELOCITY

	var input_dir := Vector2.ZERO
	if input_allowed and controls.pressed("move_left"):
		input_dir.x -= 1
	if input_allowed and controls.pressed("move_right"):
		input_dir.x += 1
	if input_allowed and controls.pressed("move_forward"):
		input_dir.y -= 1
	if input_allowed and controls.pressed("move_back"):
		input_dir.y += 1

	if input_dir.length_squared() > 0.0:
		input_dir = input_dir.normalized()
	if input_allowed:
		input_dir = san_effects.walk_direction(input_dir)

	sprinting = _can_sprint(input_dir != Vector2.ZERO and input_dir.y < 0.1)
	_update_stamina(delta, sprinting)
	var movement_speed := SPRINT_SPEED if sprinting else SPEED
	if is_crawling(): movement_speed = crawl_speed()
	elif is_crouching(): movement_speed = CROUCH_SPEED
	if not is_crawling(): movement_speed *= lerpf(1.0, BACKPEDAL_SPEED_SCALE, maxf(input_dir.y, 0.0))
	movement_speed *= injury_motion_scale()
	if standing_water() != null: movement_speed *= BunkerHazard.SETTINGS.water_stride_scale
	if crawl_transition_remaining > 0.0: movement_speed = 0.0
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized() * input_dir.length()
	if direction:
		velocity.x = direction.x * movement_speed
		velocity.z = direction.z * movement_speed
	else:
		velocity.x = 0.0
		velocity.z = 0.0

	velocity.x += released_carrier_velocity.x
	velocity.z += released_carrier_velocity.z
	var incoming := velocity
	move_and_slide()
	velocity.x -= released_carrier_velocity.x
	velocity.z -= released_carrier_velocity.z
	var on_rv := rv_support.capture(self)
	# Riding the vehicle is never a fall, however hard it bounces.
	var fall := 0.0 if on_rv and had_support else fall_damage(_landing_speed(incoming, carrier))
	if not on_rv and was_supported:
		released_carrier_velocity = support_velocity
		velocity.y += support_velocity.y
		_begin_rv_departure(carrier, support_velocity)
		incoming += support_velocity
	if _departure_profile:
		_resolve_rv_departure(incoming, delta, fall)
	elif fall > 0.0:
		blame("fall")
		take_damage(fall)

func injury_motion_scale() -> float:
	return injury_effects.motion_scale(current_player_health / maxf(max_player_health, 1.0))

## Radians turned per pixel of mouse motion.
func look_sensitivity() -> float:
	return MOUSE_SENSITIVITY * float(game_settings.get_setting(&"sensitivity")) * injury_motion_scale()

func fall_damage(impact_speed: float) -> float:
	var height: float = impact_speed * impact_speed / (2.0 * gravity)
	return max_player_health * clampf(inverse_lerp(FALL_SAFE_HEIGHT, FALL_FATAL_HEIGHT, height), 0.0, 1.0)

## Downward speed relative to the floor met this step. Spawns and teleports
## zero the velocity, so they arrive without any.
func _landing_speed(incoming: Vector3, carrier: Chassis) -> float:
	var speed := 0.0
	if not is_on_floor(): return speed
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		if collision.get_normal().dot(up_direction) < cos(floor_max_angle): continue
		var contact_rv := _find_rv_ancestor(collision.get_collider()) as Chassis
		var contact_velocity := collision.get_collider_velocity()
		if contact_rv != null:
			# Dropping back onto the vehicle just left is part of riding it.
			if contact_rv == carrier or contact_rv == _departure_rv: continue
			contact_velocity = _rv_point_velocity(contact_rv, collision.get_position())
		speed = maxf(speed, -(incoming - contact_velocity).y)
	return speed

func _begin_rv_departure(rv: Chassis, inherited: Vector3) -> void:
	if not is_instance_valid(rv) or inherited.is_zero_approx(): return
	_departure_rv = rv
	_departure_profile = rv.handling_profile
	_departure_hit = false

func _clear_rv_departure() -> void:
	_departure_rv = null
	_departure_profile = null
	_departure_stagger_remaining = 0.0

func _rv_point_velocity(rv: Chassis, point: Vector3) -> Vector3:
	return rv.linear_velocity + rv.angular_velocity.cross(point - rv.to_global(rv.center_of_mass))

func _resolve_rv_departure(incoming: Vector3, delta: float, fall: float) -> void:
	var profile := _departure_profile
	var damage := 0.0
	var slide := Vector3(released_carrier_velocity.x, 0.0, released_carrier_velocity.z)
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var contact_rv := _find_rv_ancestor(collision.get_collider()) as Chassis
		if contact_rv != null and contact_rv == _departure_rv: continue
		var contact_velocity := collision.get_collider_velocity()
		if contact_rv != null:
			contact_velocity = _rv_point_velocity(contact_rv, collision.get_position())
		var relative := incoming - contact_velocity
		var normal := collision.get_normal()
		var inward := maxf(0.0, -relative.dot(normal))
		if is_on_floor() and normal.dot(up_direction) >= cos(floor_max_angle):
			var landing_excess := maxf(0.0, inward - profile.departure_safe_landing_speed)
			var slide_excess := maxf(0.0, relative.slide(normal).length() - profile.departure_safe_slide_speed)
			damage = maxf(damage, landing_excess ** 2 + slide_excess ** 2)
		elif inward > 0.0:
			var wall_excess := maxf(0.0, inward - profile.departure_safe_wall_speed)
			damage = maxf(damage, wall_excess ** 2)
			# Remove the carry component that hit the obstacle, keeping the tangent.
			var lateral_normal := normal.slide(up_direction).normalized()
			slide -= lateral_normal * minf(0.0, slide.dot(lateral_normal))
	if is_on_floor():
		slide = slide.move_toward(Vector3.ZERO, profile.departure_ground_deceleration * delta)
	released_carrier_velocity = Vector3.ZERO if is_instance_valid(rv_support.rv) else slide
	if is_instance_valid(rv_support.rv) or (is_on_floor() and slide.is_zero_approx()):
		_departure_rv = null
		_departure_profile = null
	# One jump is charged once: the worse of the fall and the vehicle's speed.
	damage = maxf(damage * profile.departure_damage_scale, fall)
	if damage > 0.0 and not _departure_hit:
		_departure_hit = true
		_departure_stagger_remaining = profile.departure_stagger_seconds
		blame("fall")
		take_damage(damage)

func _climb_feet() -> Vector3:
	var capsule := body_collision_shape.shape as CapsuleShape3D
	return body_collision_shape.global_position - Vector3.UP * capsule.height * 0.5

func _ladder_body_position(feet: Vector3) -> Vector3:
	return feet + global_position - _climb_feet()

func _try_start_climb() -> void:
	var ascending := controls.pressed("move_forward")
	var descending := controls.pressed("move_back")
	if ascending == descending: return
	if is_gameplay_input_blocked() or get_player_mode() != PlayerMode.NORMAL: return
	if locomotion_state != LocomotionState.NORMAL or is_crawling() or is_crouching() or not can_use_hands(2): return
	if climb_reenter_cooldown_remaining > 0.0: return
	var nearest: RVLadder
	var nearest_distance := INF
	for node in get_tree().get_nodes_in_group(RVLadder.GROUP):
		if not node is RVLadder: continue
		var ladder := node as RVLadder
		if ladder.get_world_3d() != get_world_3d(): continue
		if not ladder.can_enter_from(_climb_feet(), descending): continue
		if (-global_basis.z).dot(-ladder.global_basis.z.normalized()) < LADDER_ENTRY_FACING_DOT: continue
		var distance := _climb_feet().distance_squared_to(ladder.climb_point(ladder.climb_height if descending else 0.0))
		if distance < nearest_distance:
			nearest = ladder
			nearest_distance = distance
	if nearest != null:
		begin_ladder_climb(nearest, descending)

## Shared production/test entry: no RV wall hit can authorize climbing.
func begin_ladder_climb(ladder: RVLadder, descending: bool = false) -> bool:
	if locomotion_state != LocomotionState.NORMAL or get_player_mode() != PlayerMode.NORMAL \
		or is_gameplay_input_blocked() \
		or climb_reenter_cooldown_remaining > 0.0: return false
	if not is_instance_valid(ladder) or ladder.get_world_3d() != get_world_3d(): return false
	if not ladder.can_enter_from(_climb_feet(), descending): return false
	if (-global_basis.z).dot(-ladder.global_basis.z.normalized()) < LADDER_ENTRY_FACING_DOT: return false
	if not _can_use_ladder(): return false
	add_collision_exception_with(ladder)
	if not _queue_ladder_alignment(ladder, descending):
		remove_collision_exception_with(ladder)
		return false
	ladder_landed = false
	active_climb_ladder = ladder
	active_climb_rv = ladder.get_connected_rv()
	if active_climb_rv == null: active_climb_rv = ladder
	previous_climb_rv_transform = active_climb_rv.global_transform
	previous_climb_ladder_transform = ladder.global_transform
	active_wall_normal = ladder.global_basis.z.normalized()
	climb_carrier_velocity = ClimbMath.point_velocity(active_climb_rv, global_position)
	released_carrier_velocity = Vector3.ZERO
	_clear_rv_departure()
	velocity = Vector3.ZERO
	rv_support.clear()
	locomotion_state = LocomotionState.CLIMBING
	consumables.cancel()
	weapon.cancel_actions()
	ladder.availability_changed.connect(_validate_active_ladder)
	ladder.tree_exiting.connect(_active_ladder_removed)
	_debug_climb_log("start_ok", "entered ladder %s" % ladder.name, true)
	return true

func _queue_ladder_alignment(ladder: RVLadder, descending: bool) -> bool:
	# Validate the full path, then walk it over physics frames. Keep the lift
	# separate from alignment so the capsule clears the floor/roof lip.
	var up := ladder.global_basis.y.normalized()
	var height := ladder.climb_height if descending else clampf(ladder.to_local(_climb_feet()).y, 0.0, ladder.climb_height)
	var destination := _ladder_body_position(ladder.climb_point(height) + up * 0.05)
	var raise := up * maxf(0.0, (destination - global_position).dot(up))
	var align := destination - global_position - raise
	if test_move(global_transform, raise) or test_move(Transform3D(global_basis, global_position + raise), align): return false
	ladder_transition_points.assign([ladder.to_local(_climb_feet() + raise), ladder.to_local(ladder.climb_point(height) + up * 0.05)])
	ladder_transition = LadderTransition.ENTRY
	ladder_transition_direction = -1.0 if descending else 1.0
	ladder_landing_support = null
	return true

func _process_ladder_transition(delta: float, direction: float) -> void:
	velocity = Vector3.ZERO
	if direction == 0.0: return
	if direction != ladder_transition_direction:
		# Reversing at the roof lip walks back along the transfer, rather than
		# dropping the player into the opening or forcing the original motion.
		if ladder_transition == LadderTransition.LANDING:
			_queue_ladder_alignment(active_climb_ladder, ladder_landing_at_top)
		elif ladder_transition_direction < 0.0:
			_try_ladder_landing(true)
		else:
			_abort_climb("backed away from ladder")
		return
	if ladder_transition == LadderTransition.LANDING:
		if not is_instance_valid(ladder_landing_support) or ladder_landing_support.is_queued_for_deletion() \
			or ((ladder_landing_support is Item or ladder_landing_support is RVStructurePanel) and ladder_landing_support.is_destroyed):
			_abort_climb("landing support lost")
			return
	var remaining := LADDER_TRANSITION_SPEED * delta
	while not ladder_transition_points.is_empty() and remaining > 0.00001:
		var target := _ladder_body_position(active_climb_ladder.to_global(ladder_transition_points[0]))
		var motion := target - global_position
		if motion.length() < 0.001:
			ladder_transition_points.pop_front()
			continue
		var step := motion.limit_length(remaining)
		var collision := move_and_collide(step)
		remaining -= step.length()
		if collision != null:
			_abort_climb("ladder transition blocked")
			return
		if global_position.distance_to(target) < 0.001: ladder_transition_points.pop_front()
	if ladder_transition_points.is_empty():
		if ladder_transition == LadderTransition.LANDING:
			_finish_ladder_landing()
		else:
			ladder_transition = LadderTransition.NONE

func _active_ladder_removed() -> void:
	_abort_climb("ladder removed")

func _validate_active_ladder() -> void:
	if not is_instance_valid(active_climb_ladder) or not active_climb_ladder.can_climb():
		_abort_climb("ladder unavailable")

func _apply_rv_delta_compensation() -> void:
	_validate_active_ladder()
	if locomotion_state != LocomotionState.CLIMBING: return
	if not is_instance_valid(active_climb_rv):
		_abort_climb("carrier invalid")
		return
	var carrier := active_climb_ladder.get_connected_rv()
	if carrier == null: carrier = active_climb_ladder
	if carrier != active_climb_rv:
		_abort_climb("ladder detached")
		return
	var next_transform := active_climb_rv.global_transform
	var expected_ladder := next_transform * previous_climb_rv_transform.affine_inverse() * previous_climb_ladder_transform
	if not expected_ladder.is_equal_approx(active_climb_ladder.global_transform):
		_abort_climb("ladder moved")
		return
	var delta_pos := ClimbMath.attachment_delta(previous_climb_rv_transform, next_transform, global_position)
	if delta_pos.length() > CLIMB_MAX_FRAME_DELTA:
		climb_carrier_velocity = Vector3.ZERO
		_abort_climb("rv teleported")
		return
	var rotation_delta := next_transform.basis * previous_climb_rv_transform.basis.inverse()
	active_wall_normal = active_climb_ladder.global_basis.z.normalized()
	rotate_y(rotation_delta.get_euler().y)
	climb_carrier_velocity = delta_pos / maxf(get_physics_process_delta_time(), 0.0001)
	var destination := global_position + delta_pos
	_move_with_climb_collision(delta_pos)
	previous_climb_rv_transform = next_transform
	previous_climb_ladder_transform = active_climb_ladder.global_transform
	if global_position.distance_to(destination) > 0.15:
		_abort_climb("carrier motion blocked")

func _process_climbing(delta: float) -> void:
	if _abort_climb_if_holding_large_item(): return
	_validate_active_ladder()
	if locomotion_state != LocomotionState.CLIMBING: return
	var input_allowed := not is_gameplay_input_blocked() and not is_grabbed()
	if input_allowed and controls.just_pressed("jump"):
		var carrier := active_climb_rv as Chassis
		_abort_climb("manual detach")
		_begin_rv_departure(carrier, released_carrier_velocity)
		return
	if active_climb_rv is RigidBody3D and active_climb_rv.angular_velocity.length() > CLIMB_MAX_RV_ANGULAR_SPEED:
		_abort_climb("rv angular speed too high")
		return
	var direction := 0.0
	if input_allowed and controls.pressed("move_forward"): direction += 1.0
	if input_allowed and controls.pressed("move_back"): direction -= 1.0
	if ladder_transition == LadderTransition.TOP:
		_process_ladder_top(delta, input_allowed)
		return
	if ladder_transition != LadderTransition.NONE:
		# After a manual top exit only a small vertical settling step remains;
		# gravity should not depend on which walking key reached the floor.
		if ladder_transition == LadderTransition.LANDING and ladder_landing_at_top:
			_process_ladder_transition(delta, 1.0 if input_allowed else 0.0)
		else:
			_process_ladder_transition(delta, direction)
		return
	var ladder := active_climb_ladder
	var up := ladder.global_basis.y.normalized()
	var local_feet := ladder.to_local(_climb_feet())
	if absf(local_feet.x) > 0.3 or absf(local_feet.z - ladder.climb_offset) > 0.3:
		_abort_climb("lost ladder lane")
		return
	var height := clampf(local_feet.y - 0.05, 0.0, ladder.climb_height)
	var next_height := clampf(height + direction * CLIMB_VERTICAL_SPEED * delta, 0.0, ladder.climb_height)
	var target := _ladder_body_position(ladder.climb_point(next_height) + up * 0.05)
	_move_with_climb_collision(target - global_position)
	velocity = Vector3.ZERO
	var actual_height := ladder.to_local(_climb_feet()).y - 0.05
	if direction != 0.0:
		var travelled := clampf(direction * (actual_height - height), 0.0, absf(next_height - height))
		footsteps.climb(ladder, actual_height, travelled)
	if direction > 0.0 and actual_height >= ladder.climb_height - 0.015:
		ladder_transition = LadderTransition.TOP
		ladder_top_input_ready = false
	elif direction < 0.0 and actual_height <= 0.015:
		_try_ladder_landing(false)

func _try_ladder_landing(at_top: bool) -> bool:
	var ladder := active_climb_ladder
	if not is_instance_valid(ladder): return false
	var up := Vector3.UP
	# Only settle onto the surface actually beneath the player. In particular,
	# never choose a distant authored landing and move the body towards it.
	var feet := _climb_feet()
	var query := PhysicsRayQueryParameters3D.create(feet + up * 0.1, feet - up * 0.7, collision_mask, [get_rid(), ladder.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.dot(up) < 0.85: return false
	var support := hit.collider as Node3D
	if at_top and ladder.get_connected_rv() != null and _find_rv_ancestor(support) != ladder.get_connected_rv(): return false
	if support is Item and (support.is_being_placed or support.is_destroyed or not support.freeze): return false
	var destination := _ladder_body_position(hit.position + up * 0.005)
	var lateral := (destination - global_position).slide(up)
	if test_move(global_transform, lateral) or test_move(Transform3D(global_basis, global_position + lateral), destination - global_position - lateral): return false
	ladder_transition_points.assign([ladder.to_local(_climb_feet() + lateral), ladder.to_local(hit.position + up * 0.005)])
	ladder_transition = LadderTransition.LANDING
	ladder_transition_direction = 1.0 if at_top else -1.0
	ladder_landing_support = support
	ladder_landing_at_top = at_top
	return true

func _process_ladder_top(delta: float, input_allowed: bool) -> void:
	velocity = Vector3.ZERO
	if not input_allowed: return
	var input := controls.direction()
	if not ladder_top_input_ready:
		# Held ascent input must not become a walk-off command at the last rung.
		if input.is_zero_approx(): ladder_top_input_ready = true
		return
	var motion := (global_basis * Vector3(input.x, 0.0, input.y)).slide(Vector3.UP) * SPEED * delta
	var collision := _move_with_climb_collision(motion)
	if collision != null:
		_move_with_climb_collision(collision.get_remainder().slide(collision.get_normal()).slide(Vector3.UP))
	if _try_ladder_landing(true): return
	# The ladder carries the player only while leaving its top within reach.
	# Walking into empty space beyond that reach releases to real gravity.
	var ladder := active_climb_ladder
	var distance := (_climb_feet() - ladder.climb_point(ladder.climb_height)).slide(Vector3.UP).length()
	if distance > ladder.top_exit_distance + 0.4:
		_abort_climb("walked beyond ladder top")

func _finish_ladder_landing() -> void:
	_exit_climb_to_normal()
	ladder_landed = true
	released_carrier_velocity = Vector3.ZERO
	velocity = Vector3.DOWN * 0.1
	move_and_slide()
	apply_floor_snap()
	rv_support.capture(self)

func _abort_climb(reason: String = "") -> void:
	if CLIMB_DEBUG_LOG_ABORTS and not reason.is_empty():
		print("Climb aborted: ", reason)
	if debug_climb_messages and not reason.is_empty():
		_debug_climb_log(
			"abort",
			"reason=%s side=%s pos=%s wall_n=%s" % [
				reason,
				_debug_climb_side_label(active_climb_rv, active_wall_normal),
				_debug_v3(global_position),
				_debug_v3(active_wall_normal)
			],
			true
		)
	_exit_climb_to_normal()

func _exit_climb_to_normal() -> void:
	ladder_transition = LadderTransition.NONE
	ladder_top_input_ready = false
	ladder_transition_direction = 0.0
	ladder_transition_points.clear()
	ladder_landing_support = null
	ladder_landed = false
	if is_instance_valid(active_climb_ladder):
		remove_collision_exception_with(active_climb_ladder)
		if active_climb_ladder.availability_changed.is_connected(_validate_active_ladder):
			active_climb_ladder.availability_changed.disconnect(_validate_active_ladder)
		if active_climb_ladder.tree_exiting.is_connected(_active_ladder_removed):
			active_climb_ladder.tree_exiting.disconnect(_active_ladder_removed)
	active_climb_ladder = null
	previous_climb_ladder_transform = Transform3D.IDENTITY
	if locomotion_state == LocomotionState.CLIMBING:
		released_carrier_velocity = climb_carrier_velocity
		velocity = climb_carrier_velocity
	locomotion_state = LocomotionState.NORMAL
	active_climb_rv = null
	previous_climb_rv_transform = Transform3D.IDENTITY
	climb_contact_grace_remaining = 0.0
	climb_reenter_cooldown_remaining = CLIMB_REENTER_COOLDOWN
	active_wall_normal = Vector3.ZERO
	climb_carrier_velocity = Vector3.ZERO
	_sync_body_collision_to_locomotion()

func _update_food_bar() -> void:
	if health_bar and health_bar.has_method("set_food"):
		health_bar.set_food(survival.hunger)
	if inventory_ui:
		inventory_ui.set_consumable_hint(consumables.hud_data(self))

func _update_san_bar() -> void:
	if health_bar:
		health_bar.set_san(survival.san)

func drain_san(amount: float) -> void:
	survival.drain_san(amount)
	_update_san_bar()

func recover_san(amount: float) -> void:
	survival.recover_san(amount)
	if survival.san >= PlayerSanEffects.THRESHOLD: san_effects.request_vision_recovery()
	_update_san_bar()

func hallucinated_driving_input(turn: float, throttle: float, braking := false) -> Vector2:
	return san_effects.driving_input(turn, throttle, braking)

func clear_driving_throttle() -> void:
	san_effects.clear_driving_throttle()

func gear_change_misses() -> bool:
	return san_effects.gear_misses(survival.san)

func _cancel_drive_direction() -> void:
	if not is_instance_valid(seated_in): return
	var rv := ClimbMath.find_rv_ancestor(seated_in) as Chassis
	if rv: rv.cancel_drive_direction()

func _advance_san_effects(delta: float) -> void:
	if not controls.is_local(): return # Hallucinations run where they are seen.
	var control := PlayerSanEffects.InputMode.NONE
	if PlayerSurvival.simulation_active(self) and not is_gameplay_input_blocked():
		var mode := get_player_mode()
		if mode == PlayerMode.SEATED:
			control = PlayerSanEffects.InputMode.DRIVE
		elif mode == PlayerMode.NORMAL and locomotion_state == LocomotionState.NORMAL:
			control = PlayerSanEffects.InputMode.WALK
	san_effects.advance(delta, survival.san, control)

func _advance_survival(delta: float, rest_recovery := 0.0) -> void:
	if PlayerSurvival.simulation_active(self):
		var ticks := 0 if god_mode else survival.advance(delta)
		if rest_recovery <= 0.0: sanity.advance(self, delta)
		for tick in mini(ticks, ceili(current_player_health / Difficulty.damage_scale())):
			if is_player_dead: break
			# Starvation neither observes nor changes combat invulnerability.
			consumables.cancel()
			_commit_health_loss(1.0, InjuryEffects.Cause.STARVATION)
		if rest_recovery > 0.0 and not is_player_dead: recover_san(rest_recovery)
	_update_food_bar()
	_update_san_bar()

func _physics_process(delta):
	if puppet and mirrored: return
	sprinting = sprinting and puppet
	if not controls.pressed("sprint"): _sprint_release_required = false
	if not mirrored:
		var survival_delta := sleep.advance(self, delta)
		sitting.advance(self, delta)
		_advance_survival(survival_delta, sleep.recover_amount(survival_delta) if sleep.active() else 0.0)
		consumables.advance_healing(self, delta)
		consumables.advance(self, 0.0)
	_update_food_bar()
	# Cover restored/direct inventory changes before applying any carrier motion.
	_abort_climb_if_holding_large_item()
	_advance_san_effects(delta)
	_advance_flashlight(delta)
	_advance_disposable_lights(delta)
	if is_player_dead:
		return
	navigation.advance(self, delta)
	crawl_transition_remaining = maxf(0.0, crawl_transition_remaining - delta)
	var freeze_ui_movement := sitting.active() or in_ui_mode and (_ui_freezes_movement or sleep.active() or is_grabbed() or is_cheat_flying())
	if is_instance_valid(seated_in) or freeze_ui_movement or locomotion_state in [LocomotionState.CLIMBING, LocomotionState.FLYING]:
		_update_stamina(delta, false)
	if damage_cooldown > 0.0:
		damage_cooldown = maxf(0.0, damage_cooldown - delta)
	_sync_body_collision_to_locomotion()
	if is_executing():
		_update_stamina(delta, false)
		grab_control.advance_execution(delta)
		return
	if is_instance_valid(seated_in):
		global_transform = seated_in.global_transform.orthonormalized()
		return
	if freeze_ui_movement or mirrored and host_holds:
		return
	if puppet:
		drowning.advance(delta)
		if in_ui_mode: return
		consumables.advance(self, delta)
		placement.update_ghost(self)
		return
	if locomotion_state == LocomotionState.NORMAL and drowning.advance(delta):
		return
	_update_crouch()

	if climb_reenter_cooldown_remaining > 0.0:
		climb_reenter_cooldown_remaining = maxf(0.0, climb_reenter_cooldown_remaining - delta)

	match locomotion_state:
		LocomotionState.FLYING:
			_process_cheat_flight(delta)
		LocomotionState.NORMAL:
			if not is_grabbed(): _try_start_climb()
			# If already within reach, catch before the walking step overshoots
			# the lane and the alignment has to pull the player backwards.
			if locomotion_state == LocomotionState.NORMAL:
				_process_normal_movement(delta)
				if not is_grabbed(): _try_start_climb()
		LocomotionState.CLIMBING:
			_apply_rv_delta_compensation()
			if locomotion_state == LocomotionState.CLIMBING and not in_ui_mode:
				_process_climbing(delta)

	if in_ui_mode:
		return
	if mirrored: return
	# Climbing can start in this movement step; cancel before another tick.
	consumables.advance(self, delta)
	placement.update_ghost(self)



func standing_water() -> Node3D:
	var interior := get_parent() as PoiInterior
	return interior.water_at(feet_position()) if interior != null else null

func feet_position() -> Vector3:
	var capsule := body_collision_shape.shape as CapsuleShape3D
	var half_axis := (capsule.height * 0.5 - capsule.radius) * absf(body_collision_shape.global_basis.y.y)
	return body_collision_shape.global_position - Vector3.UP * (half_axis + capsule.radius)


## Names what is about to harm the player. It counts for harm done in the same frame only.
func blame(source: String) -> void:
	_blamed = source
	_blamed_at = Engine.get_process_frames()

func take_damage(amount: float, cause := InjuryEffects.Cause.IMPACT, severed_limb := false) -> void:
	if god_mode or is_player_dead: return
	if damage_cooldown > 0.0: return
	if not is_finite(amount) or amount <= 0.0: return
	if mirrored:
		damage_cooldown = 0.5
		if not puppet: Coop.ask(self, &"suffer", [amount, cause, _blamed if _blamed_at == Engine.get_process_frames() else HARM_NAMES[cause]])
		return
	if sleep.active(): sleep.request_wake()
	sitting.request_stand()
	consumables.cancel()
	damage_cooldown = 0.5  # Half second invincibility after hit
	_commit_health_loss(amount, cause, severed_limb)
	print("Player took ", amount, " damage! HP: ", current_player_health, "/", max_player_health)

## The one way damage reaches health, so difficulty scales it here. kill() and the
## executions set health directly and stay deaths on every level.
func _commit_health_loss(amount: float, cause: InjuryEffects.Cause, severed_limb := false) -> void:
	if god_mode: return
	amount *= Difficulty.damage_scale()
	var before := current_player_health
	current_player_health = maxf(0.0, before - amount)
	if current_player_health < before and interaction != null: interaction.interrupt_field_repair()
	_update_health_bar()
	if current_player_health == 0.0:
		if _blamed_at != Engine.get_process_frames(): blame(HARM_NAMES[cause])
		_player_die(cause == InjuryEffects.Cause.CRASH)
	elif current_player_health < before:
		body_audio.hurt()
		injury_effects.play_hit((before - current_player_health) / maxf(max_player_health, 1.0), cause, severed_limb)

func start_cabin_injury_effect(rv: Chassis, speed_change: float) -> bool:
	if god_mode or is_player_dead or is_grabbed() or damage_cooldown > 0.0 or (_departure_rv == rv and _departure_hit): return false
	if not is_instance_valid(seated_in) or ClimbMath.find_rv_ancestor(seated_in) != rv: return false
	var injury := RVCrashDamage.injury(rv.handling_profile, speed_change, true)
	var damage: float = injury.get("damage", 0.0) * Difficulty.damage_scale()
	var fraction := damage / maxf(max_player_health, 1.0)
	if damage >= current_player_health or fraction < InjuryEffects.BLACKOUT_THRESHOLD: return false
	injury_effects.play_hit(fraction, InjuryEffects.Cause.CRASH, false, true)
	return true

func apply_crash_hit(rv: Chassis, event_id: int, speed_change: float, inherited: Vector3, seated: bool, rng: RandomNumberGenerator = null) -> bool:
	if is_player_dead or not is_instance_valid(rv) or not is_finite(speed_change) or not inherited.is_finite(): return false
	var source := rv.get_instance_id()
	if source == _crash_source_id and event_id <= _crash_event: return false
	var consequences := RVCrashDamage.injury(rv.handling_profile, speed_change, seated)
	if consequences.is_empty(): return false
	_crash_source_id = source
	_crash_event = event_id
	var departure_already_hit := _departure_rv == rv and _departure_hit
	if _departure_rv == rv: _departure_hit = true
	var protected := god_mode or damage_cooldown > 0.0 or departure_already_hit
	var retain_seat := seated and is_instance_valid(seated_in)
	var attached := rv_support.rv == rv or active_climb_rv == rv
	if not retain_seat and (attached or _departure_rv == rv):
		if active_climb_rv == rv: _abort_climb("vehicle crash")
		rv_support.clear()
		_move_with_climb_collision(Vector3.UP * 0.15)
		velocity.y = maxf(inherited.y, rv.handling_profile.crash_launch_lift)
		released_carrier_velocity = inherited.slide(Vector3.UP)
		_begin_rv_departure(rv, inherited)
		_departure_hit = true
	if protected: return false
	var lost_limb := false
	if rng == null: rng = RandomNumberGenerator.new()
	if consequences.sever_chance > 0.0 and rng.randf() < consequences.sever_chance:
		var limbs: Array[StringName] = []
		for part: StringName in [&"left_arm", &"right_arm", &"left_leg", &"right_leg"]:
			if body_state.has_part(part): limbs.append(part)
		if not limbs.is_empty():
			lost_limb = sever_part(limbs[rng.randi_range(0, limbs.size() - 1)], {"launch_velocity": inherited})
	take_damage(consequences.damage, InjuryEffects.Cause.CRASH, lost_limb)
	return true

## Lethal contact ignores the ordinary damage cooldown.
## sudden cuts the view to black at once, for a death that has already taken it.
func kill(sudden := false) -> void:
	kill_from(DeathReason.ORDINARY, sudden)

func kill_from(reason: DeathReason, sudden := false) -> void:
	if god_mode or is_player_dead or mirrored: return
	current_player_health = 0.0
	_update_health_bar()
	_player_die(sudden, reason)

## One explosion owns one hurt-cooldown decision, including all of its cuts.
## Capture platform motion before a leg cut can force the player out of a seat.
func apply_explosion_hit(amount: float, limb_count: int = 0, blast_impulse: Vector3 = Vector3.ZERO) -> bool:
	if god_mode or is_player_dead or damage_cooldown > 0.0 or not is_finite(amount) or amount <= 0.0 or not blast_impulse.is_finite(): return false
	if sleep.active(): sleep.request_wake()
	sitting.request_stand()
	consumables.cancel()
	var inherited := velocity
	if locomotion_state == LocomotionState.CLIMBING:
		inherited = climb_carrier_velocity
	elif is_instance_valid(seated_in):
		inherited = ClimbMath.point_velocity(_find_rv_ancestor(seated_in), global_position)
	elif is_instance_valid(rv_support.rv):
		inherited += rv_support.carrier_velocity
	else:
		inherited += Vector3(released_carrier_velocity.x, 0, released_carrier_velocity.z)
	damage_cooldown = 0.5
	var remaining: Array[StringName] = []
	for part: StringName in [&"left_arm", &"right_arm", &"left_leg", &"right_leg"]:
		if body_state.has_part(part): remaining.append(part)
	# Uniform draws without replacement. The head is never a blast-cut target.
	var lost_limb := false
	for cut in mini(clampi(limb_count, 0, 2), remaining.size()):
		var index := randi_range(0, remaining.size() - 1)
		lost_limb = sever_part(remaining[index], {"launch_velocity": inherited, "blast_impulse": blast_impulse}) or lost_limb
		remaining.remove_at(index)
	_commit_health_loss(amount, InjuryEffects.Cause.BLAST, lost_limb)
	if is_player_dead:
		# Deferred ragdoll start consumes the completed explosion velocity.
		death_velocity = inherited + blast_impulse
	return true

func _update_health_bar():
	if health_bar and health_bar.has_method("set_health"):
		health_bar.set_health(current_player_health, max_player_health)

func turn_to_copper() -> void:
	if god_mode or is_player_dead or mirrored: return
	blame("bronze statue")
	_copper_death = true
	CopperCast.leave(self)
	kill(true)

func _player_die(sudden := false, reason := DeathReason.ORDINARY):
	if is_player_dead: return
	death_cause = _blamed if _blamed_at == Engine.get_process_frames() else HARM_NAMES[InjuryEffects.Cause.IMPACT]
	san_effects.reset()
	injury_effects.reset()
	consumables.cancel()
	weapon.cancel_actions()
	# A cast already owns the visible body on a copper death.
	_death_corpse_released = _copper_death
	var sunk: bool = drowning.active
	drowning.reset()
	close_settings()
	var was_seated := is_instance_valid(seated_in)
	var death_view: Vector3 = (seated_in.seat_camera.global_basis if was_seated else camera.global_basis).get_euler()
	var carrier: Node3D = ClimbMath.find_rv_ancestor(seated_in) if was_seated else rv_support.rv
	if is_instance_valid(active_climb_rv): carrier = active_climb_rv
	var cabin := not is_instance_valid(active_climb_rv) and carrier is Chassis and Chassis.CABIN.has_point(carrier.to_local(global_position + Vector3.UP * 0.15))
	var drop_anchor := global_position
	var released_motion := released_carrier_velocity
	grab_control.clear_view_recovery()
	is_player_dead = true
	var dropped: Array[Dictionary] = []
	if drop_backpack_on_death and not inventory.items.is_empty():
		if reason == DeathReason.ORDINARY:
			_sync_held_item_state()
			_set_flashlight_off_at(inventory.active_slot)
			dropped.assign(inventory.items.filter(func(item: Dictionary) -> bool: return not item.is_empty()))
		inventory.items.clear()
		inventory.active_slot = 0
		_equip_active_slot()
		_update_inventory_display()
	_advance_flashlight(0.0)
	if is_grabbed(): grab_control.end("death")
	cancel_equipment_placement()
	if is_instance_valid(seated_in): seated_in.exit_seat(true)
	# Use the body's release point unless the forced seat exit left the cabin.
	if not cabin or Chassis.CABIN.has_point(carrier.to_local(global_position + Vector3.UP * 0.15)):
		drop_anchor = global_position
	death_velocity = velocity + grab_control.release_velocity
	grab_control.release_velocity = Vector3.ZERO
	if locomotion_state == LocomotionState.CLIMBING:
		death_velocity = climb_carrier_velocity
	elif is_instance_valid(rv_support.rv):
		death_velocity += rv_support.carrier_velocity
	elif not was_seated:
		# Airborne locomotion stores released horizontal platform motion outside
		# velocity. Seat exit already supplies the full world velocity itself.
		death_velocity += Vector3(released_carrier_velocity.x, 0, released_carrier_velocity.z)
	_exit_climb_to_normal()
	rv_support.clear()
	_clear_rv_departure()
	released_carrier_velocity = Vector3.ZERO
	velocity = Vector3.ZERO
	# Seat/grab cleanup relinquishes its camera. Keep that final world view
	# while restoring ordinary controller yaw and local pitch ownership.
	if not sleep.active():
		global_rotation.y = death_view.y
		camera.rotation = Vector3(clampf(death_view.x, deg_to_rad(-80), deg_to_rad(80)), 0, 0)
	exit_ui_mode()
	if is_instance_valid(held_item_node): held_item_node.hide()
	print(">>> PLAYER DIED! <<<")
	recovery.begin(sudden, sunk)
	# A hit may arrive while physics queries are being flushed.
	if not dropped.is_empty():
		_drop_death_backpack.call_deferred(dropped, drop_anchor, carrier, cabin, released_motion)
	_begin_death_physics.call_deferred()

func _drop_death_backpack(entries: Array[Dictionary], anchor: Vector3, carrier: Node3D, cabin: bool, released_motion: Vector3) -> void:
	var parent := WorldEntities.get_container(self)
	var layout := preload("res://player/player_death_drops.gd").new(self, anchor, carrier if cabin else null)
	# Large items have fewer clear poses, so give them first choice.
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.is_large and not b.is_large)
	for entry in entries:
		var scene := load(entry.scene_path) as PackedScene
		var prop := scene.instantiate() as Node3D
		_restore_prop_state(prop, entry)
		var pose: Transform3D = layout.place(prop)
		var motion := ClimbMath.point_velocity(carrier, pose.origin) if is_instance_valid(carrier) else released_motion
		_spawn_dropped_item(prop, pose, motion, parent)

func _begin_death_physics() -> void:
	if not is_player_dead: return
	_sync_body_collision_to_locomotion()
	visible = true
	grab_control.clear_execution_observer()
	if not recovery.watched: controls.take_view(camera)
	ragdoll_control.start(death_velocity)
	if recovery.phase == recovery.Phase.IDLE: recovery.begin()
	if _death_corpse_released: ragdoll_control.release_body_for_recycling()

func _respawn():
	if mirrored or recovery.phase == recovery.Phase.WAITING: return
	if not is_player_dead or recovery.awaiting_print() or recovery.condemned or recovery.lost: return
	if recovery.phase != recovery.Phase.IDLE and not recovery.attempted: return
	if ragdoll_control.active:
		var standing: Vector3 = ragdoll_control.recovery_position()
		if not standing.is_finite(): return
		_leave_dead_body()
		global_transform = Transform3D(Basis(Vector3.UP, global_rotation.y), standing)
	elif not _standing_volume_clear(global_position):
		return
	_finish_respawn(false)

func _leave_dead_body() -> void:
	if not _death_corpse_released: load("res://props/corpse.gd").leave_player(self)
	ragdoll_control.stop()

func _start_printed_ragdoll(target: Transform3D, printed_crouching: bool, inherited_velocity: Vector3) -> void:
	global_transform = target
	body_state.reset()
	_death_corpse_released = false
	crouching = printed_crouching
	_apply_body_capabilities()
	get_node("Visuals/Locomotion").reset_posture()
	reset_physics_interpolation()
	ragdoll_control.start(inherited_velocity)

func _finish_respawn(printed_crouching: bool) -> void:
	grab_control.clear_execution_observer()
	body_state.reset()
	survival.reset()
	consumables.reset_effects()
	_death_corpse_released = false
	_copper_death = false
	crawl_transition_remaining = 0.0
	crouching = printed_crouching
	is_player_dead = false
	_apply_body_capabilities()
	get_node("Visuals/Locomotion").reset_posture()
	velocity = Vector3.ZERO
	released_carrier_velocity = Vector3.ZERO
	rv_support.clear()
	_apply_body_collision()
	_sync_body_collision_to_locomotion()
	set_process_unhandled_input(true)
	controls.take_view(camera)
	controls.capture_mouse()
	_equip_active_slot()
	reset_physics_interpolation()
	current_player_health = max_player_health
	current_stamina = MAX_STAMINA
	stamina_exhausted = false
	stamina_recovery_delay_remaining = 0.0
	_update_health_bar()
	_update_stamina_bar()
	_update_food_bar()
	_update_san_bar()
	body_state_changed.emit()
	recovery.wake()
	print("Player respawned!")

func refresh_inventory() -> void:
	consumables.advance(self, 0.0)
	_abort_climb_if_holding_large_item()
	_update_inventory_display()
	_equip_active_slot()

func is_grabbed() -> bool:
	return is_instance_valid(grab_control) and grab_control.active()

## Hangs from the Raker's hands during a grab, then lands back on its feet.
func limp_body() -> Node:
	return get_node("Visuals/LimpBody")

func can_be_grabbed() -> bool:
	return not is_crawling() and not drowning.active and is_instance_valid(grab_control) and grab_control.can_begin()

func begin_grab(captor: Node3D, required: int) -> bool:
	if not can_be_grabbed() or not grab_control.begin(captor, required): return false
	_cancel_drive_direction()
	return true

func can_be_executed() -> bool:
	return is_instance_valid(grab_control) and grab_control.can_begin_execution()

func is_executing() -> bool:
	return is_instance_valid(grab_control) and grab_control.is_executing()

func execution_contact_position() -> Vector3:
	# Use the real torso rather than camera/root height for seated, climbing
	# and prone poses. The geometry remains the production player's skin.
	var visuals := get_node_or_null("Visuals")
	if visuals != null and visuals.get("skeleton") is Skeleton3D:
		var skeleton: Skeleton3D = visuals.skeleton
		for name in ["spine_02", "chest", "spine_01"]:
			var bone := skeleton.find_bone(name)
			if bone >= 0: return (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin
	return to_global(Vector3(0, .42 if is_crawling() else 1.25, 0))

## The chest of the standing skin, player-local: where a prone survivor's chest goes
## once the giant's hand has stood them upright.
func upright_chest_local() -> Vector3:
	var visuals := get_node_or_null("Visuals")
	if visuals != null and visuals.get("skeleton") is Skeleton3D:
		var skeleton: Skeleton3D = visuals.skeleton
		for name in ["spine_02", "chest", "spine_01"]:
			var bone := skeleton.find_bone(name)
			if bone >= 0: return to_local(skeleton.global_transform * skeleton.get_bone_global_rest(bone).origin)
	return Vector3(0, 1.25, 0)

func begin_execution(owner: Node3D, anchor: Node3D, look_target: Node3D) -> bool:
	return grab_control.begin_execution(owner, anchor, look_target)

func cancel_execution(owner: Node3D, reason: String = "cancelled") -> void:
	if is_executing() and grab_control.captor == owner: grab_control.end(reason)

func complete_execution(owner: Node3D) -> bool:
	if god_mode or not is_executing() or grab_control.captor != owner or grab_control.execution_finished or is_player_dead: return false
	grab_control.execution_finished = true
	# Batch all surviving parts before capabilities/death are evaluated. Head
	# remains last for detached-head camera/ragdoll handoff, exactly once.
	_crush_body({"captor": owner, "source": "slender_speaker_execution", "hold_in_mouth": false})
	recovery.play_crush()
	return true

func crush_in_scrapper(owner: Node3D) -> bool:
	if god_mode or is_player_dead or not is_instance_valid(owner) or not WorldEntities.same_world(self, owner) or not owner.has_method("is_powered_feed") or not owner.is_powered_feed(): return false
	current_player_health = 0.0
	_update_health_bar()
	blame("scrapper")
	_player_die(false, DeathReason.SCRAPPER) # Rollers cut only contacting branches.
	return true

func scrapper_contact_part(owner: Node3D) -> StringName:
	var nearest: StringName = &""
	var height := INF
	for part: StringName in PlayerBodyState.PARTS:
		if not body_state.has_part(part): continue
		if part == &"head" and (body_state.has_part(&"left_arm") or body_state.has_part(&"right_arm") or body_state.has_part(&"left_leg") or body_state.has_part(&"right_leg")): continue
		for key: String in ragdoll_control.bodies:
			if not ragdoll_control.part_contains_bone(part,key): continue
			var point := owner.to_local(ragdoll_control.bodies[key].global_position)
			if absf(point.x) < .40 and absf(point.z) < .40 and point.y < .82 and point.y < height:
				height = point.y
				nearest = part
	return nearest

func sever_scrapper_part(part: StringName, owner: Node3D) -> bool:
	var claim: Variant = get_meta(&"scrapper_living_owner") if has_meta(&"scrapper_living_owner") else null
	if not is_player_dead or not ragdoll_control.active or not claim is WeakRef or claim.get_ref() != owner or not body_state.has_part(part) or scrapper_contact_part(owner) != part: return false
	ragdoll_control.capture_physical_pose()
	var key: String = preload("res://player/player_dismemberment_visual.gd").ROOTS[String(part)]
	var bone: PhysicalBone3D = ragdoll_control.bodies[key]
	var detached: Node3D = get_node("Visuals").detach_part(part,{"source":"scrapper","scrapper":owner,"hold_in_mouth":false,"launch_velocity":bone.linear_velocity,"angular_velocity":bone.angular_velocity})
	if part == &"head": ragdoll_control.follow_detached_head(detached,camera.global_transform)
	body_state.sever(part)
	ragdoll_control.remove_scrapper_branch(part)
	get_node("Visuals").apply_body_state()
	body_state_changed.emit()
	return true

func _crush_body(context: Dictionary) -> void:
	if god_mode: return
	if context.get("captor") is Monster: blame(context.captor.monster_name.to_lower())
	_execution_crush_in_progress = true
	for part: StringName in [&"left_arm", &"right_arm", &"left_leg", &"right_leg", &"head"]:
		sever_part(part, context)
	_execution_crush_in_progress = false
	current_player_health = 0.0
	_apply_body_capabilities()
	_update_health_bar()
	_player_die()

func release_death_corpse() -> CorpseProp:
	if not is_player_dead or not ragdoll_control.active or _death_corpse_released: return null
	var corpse: CorpseProp = load("res://props/corpse.gd").leave_player(self)
	_death_corpse_released = true
	ragdoll_control.release_body_for_recycling()
	return corpse

func end_grab(captor: Node3D, reason: String) -> void:
	if grab_control.captor == captor: grab_control.end(reason)

func submit_struggle() -> bool:
	return grab_control.submit_struggle()

func grab_contact_position(side: int, captor: Node3D) -> Vector3:
	var origin := grab_contact_origin()
	if is_grabbed() and is_instance_valid(grab_control.camera): origin = grab_control.camera.global_position
	return captor.grab.head_grip(origin, captor.global_basis, side)

func grab_contact_origin() -> Vector3:
	var view: Camera3D = seated_in.seat_camera if is_instance_valid(seated_in) else camera
	# Stable body/seat anchor for approach checks; visual hands follow the head.
	if is_grabbed(): return view.get_parent().to_global(grab_control.camera_rest_position)
	return view.global_position

func apply_grab_clamp(captor: Node3D) -> void:
	# The teeth close before the tearing damage: a jolt and a first spray.
	if god_mode or not is_grabbed() or grab_control.captor != captor or is_player_dead: return
	grab_control.bite_clamp()
	var visuals := get_node_or_null("Visuals")
	if visuals != null and visuals.has_method("bite_contact"):
		preload("res://player/player_gore.gd").spawn(self, visuals.bite_contact(captor.grab.bite_part).origin, {"captor": captor, "minor": true})

func apply_grab_bite(captor: Node3D, fatal: bool) -> void:
	if god_mode or not is_grabbed() or grab_control.captor != captor or is_player_dead: return
	grab_control.bite_impact()
	if captor is Monster: blame(captor.monster_name.to_lower())
	consumables.cancel()
	var head_bite := fatal or not body_state.has_part(&"left_arm")
	if head_bite:
		current_player_health = 0.0
		sever_part(&"head", {"captor": captor})
		_update_health_bar()
		return
	damage_cooldown = .5
	var lost_limb := sever_part(&"left_arm", {"captor": captor})
	_commit_health_loss(50.0, InjuryEffects.Cause.IMPACT, lost_limb)

func is_crawling() -> bool:
	return not body_state.has_part(&"left_leg") or not body_state.has_part(&"right_leg")

func is_crouching() -> bool:
	return crouching and not is_crawling()

func _update_crouch() -> void:
	# Ownership/input locks preserve the current contact volume and pose.
	if is_gameplay_input_blocked() or is_grabbed() or get_player_mode() != PlayerMode.NORMAL: return
	if locomotion_state != LocomotionState.NORMAL or is_crawling(): return
	if controls.pressed("crouch"):
		if not crouching and is_on_floor():
			crouching = true
			grab_control.clear_view_recovery()
			_apply_body_collision()
	elif crouching and _crouch_standing_volume_clear():
		crouching = false
		grab_control.clear_view_recovery()
		_apply_body_collision()

func _crouch_standing_volume_clear() -> bool:
	if not is_inside_tree() or standing_collision_shape == null: return false
	var query := PhysicsShapeQueryParameters3D.new()
	# Ignore only the resting floor tolerance, as in printed-body transfers.
	var capsule := standing_collision_shape.duplicate() as CapsuleShape3D
	capsule.radius = maxf(.01, capsule.radius - .005)
	capsule.height = maxf(capsule.radius * 2, capsule.height - .01)
	query.shape = capsule
	query.transform = global_transform * standing_collision_transform
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func usable_arms() -> int:
	return int(body_state.has_part(&"left_arm")) + int(body_state.has_part(&"right_arm"))

func can_use_hands(required: int = 1) -> bool:
	return not is_player_dead and body_state.has_part(&"head") and usable_arms() >= required

func can_drive() -> bool:
	return not is_crawling() and can_use_hands() and not inventory.is_holding_large_item()

func can_hold_item_while_driving() -> bool:
	# Pistols use a two-hand grip despite fitting in a normal inventory slot.
	return can_use_hands(2) and not is_grabbed() and not inventory.is_holding_large_item() and is_instance_valid(held_item_node) and not held_item_node is Pistol

func crawl_speed() -> float:
	if usable_arms() == 0: return 0.0
	if usable_arms() == 1: return CRAWL_ONE_ARM_SPEED
	return CRAWL_ONE_LEG_SPEED if body_state.has_part(&"left_leg") or body_state.has_part(&"right_leg") else CRAWL_NO_LEGS_SPEED

func sever_part(part: StringName, context: Dictionary = {}) -> bool:
	if god_mode or is_player_dead or not PlayerBodyState.PARTS.has(part) or not body_state.has_part(part): return false
	consumables.cancel()
	var was_crawling := is_crawling()
	var visuals := get_node_or_null("Visuals")
	# Capture the current animated limb before hiding its mesh and bone branch.
	if visuals and visuals.has_method("detach_part"):
		var detached: Node3D = visuals.detach_part(part, context)
		if part == &"head" and is_instance_valid(detached):
			var view: Camera3D = seated_in.seat_camera if is_instance_valid(seated_in) else camera
			ragdoll_control.follow_detached_head(detached, view.global_transform)
	body_state.sever(part)
	if not was_crawling and is_crawling(): crawl_transition_remaining = 0.45
	if not _execution_crush_in_progress: _apply_body_capabilities()
	if part == &"head" and not _execution_crush_in_progress:
		current_player_health = 0.0
		_update_health_bar()
		_player_die()
	return true

func _apply_body_capabilities() -> void:
	if is_crawling():
		crouching = false
		grab_control.clear_view_recovery()
	if locomotion_state == LocomotionState.CLIMBING and (is_crawling() or not can_use_hands(2)):
		_abort_climb("limb lost")
	if is_placing_equipment() and not can_use_hands(2 if inventory.active_item().get("is_large", false) else 1):
		cancel_equipment_placement()
	if body_state.has_part(&"head") and is_instance_valid(seated_in) and not can_drive(): seated_in.exit_seat(true)
	var interact := camera.get_node_or_null("InteractRay") if is_instance_valid(camera) else null
	if interact and interact.has_method("cancel_body_operations"): interact.cancel_body_operations()
	_apply_body_collision.call_deferred()
	var visuals := get_node_or_null("Visuals")
	if visuals and visuals.has_method("apply_body_state"): visuals.apply_body_state()
	_equip_active_slot()
	_update_inventory_display()
	_advance_flashlight(0.0)
	body_state_changed.emit()

func _apply_body_collision() -> void:
	if not is_instance_valid(body_collision_shape) or standing_collision_shape == null: return
	if sleep.active():
		body_collision_shape.shape = sleep.capsule
		body_collision_shape.transform = PlayerSleep.POSE_COLLISION
	elif sitting.active():
		body_collision_shape.shape = sitting.capsule
		body_collision_shape.transform = PlayerSitting.POSE_COLLISION
	elif is_crawling():
		var capsule := CapsuleShape3D.new()
		capsule.radius = CRAWL_RADIUS
		capsule.height = CRAWL_ONE_LEG_LENGTH if body_state.has_part(&"left_leg") or body_state.has_part(&"right_leg") else CRAWL_NO_LEGS_LENGTH
		body_collision_shape.shape = capsule
		var standing_capsule := standing_collision_shape as CapsuleShape3D
		var sole_y := standing_collision_transform.origin.y - standing_capsule.height * 0.5
		body_collision_shape.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, sole_y + capsule.radius, 0))
	elif crouching:
		var capsule := standing_collision_shape.duplicate() as CapsuleShape3D
		var sole_y := standing_collision_transform.origin.y - capsule.height * .5
		capsule.height = CROUCH_HEIGHT
		body_collision_shape.shape = capsule
		body_collision_shape.transform = standing_collision_transform
		body_collision_shape.position.y = sole_y + capsule.height * .5
	else:
		body_collision_shape.shape = standing_collision_shape
		body_collision_shape.transform = standing_collision_transform
	_sync_body_collision_to_locomotion()

func _standing_volume_clear(at: Vector3) -> bool:
	if not is_inside_tree() or standing_collision_shape == null: return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = standing_collision_shape
	query.transform = Transform3D(global_basis, at) * standing_collision_transform
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
