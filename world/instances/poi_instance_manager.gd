extends Node
class_name PoiInstanceManager
## Root world keeps simulating. Only the player changes World3D/viewport.
const DOOR_OPEN := preload("res://assets/audio/events/actions/poi_door_open.tres")
const DOOR_CLOSE := preload("res://assets/audio/events/actions/poi_door_close.tres")

var active_id: String = ""
var interior: PoiInterior
var viewport: SubViewport
enum State { OUTDOOR, ENTERING, INDOOR, LEAVING, FAILED }
var state := State.OUTDOOR
var operation := 0
var transition_timeout_ms := 60000
var show_transition_progress := true
var _deadline := 0
var last_error := ""
var interior_factory: Callable
var busy := false
var saved_instances: Dictionary = {}
var _entry_counts: Dictionary[String, int] = {}
var stream_anchor := Vector3.ZERO
var active_title: String = "MAINTENANCE"
var _player: Node3D
var _home: Node
var _return_transform := Transform3D.IDENTITY
var _route_stack: Array[Dictionary] = []
var _room_reverb: AudioEffectReverb
var _room_tone: AudioStream
var _stray_sounds := true
var _retained_viewport: SubViewport
var _retained_interior: PoiInterior
var _retained_title := ""
var _layer: CanvasLayer
var _display: TextureRect
var _status: Label
@onready var game_settings = get_node("/root/GameSettings")

func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	_display = TextureRect.new()
	_display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display.stretch_mode = TextureRect.STRETCH_SCALE
	_display.hide()
	_layer.add_child(_display)
	# Keep status separate from the canvas compositing the interior's 3D view.
	var status_layer := CanvasLayer.new()
	status_layer.layer = 20
	add_child(status_layer)
	HUDVisibility.attach(status_layer)
	_status = Label.new()
	_status.position = Vector2(24, 50)
	_status.add_theme_font_size_override("font_size", 22)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_layer.add_child(_status)

func register_entrance(building: Node3D, seed_value: int, stable_id: String = "") -> void:
	var door := building.get_node_or_null(NodePath(building.get_meta("poi_entrance_path", ^"Entrance"))) as PoiEntrance
	if door == null: return
	var id := stable_id if not stable_id.is_empty() else "%d:%s" % [seed_value, building.global_position]
	door.entry_requested.connect(func(player: Node3D, _destination: StringName) -> void:
		enter.call_deferred(player, building, id, seed_value))
	building.set_meta("poi_id", id)
	building.set_meta("poi_seed", seed_value)
	building.add_to_group("poi_entrances")
	var network := DispatchNetwork.find(get_parent())
	if network != null and building is ModularMegashelter: network.register_building(building, id)

func enter(player: Node3D, building: Node3D, id: String, seed_value: int) -> void:
	if busy or not active_id.is_empty() or not is_instance_valid(building) or not is_instance_valid(player):
		return
	var return_point := building.get_node_or_null(NodePath(building.get_meta("poi_return_path", ^"ReturnPoint"))) as Marker3D
	if return_point == null:
		return
	if not player.enter_ui_mode(true):
		return
	busy = true
	state = State.ENTERING
	operation += 1
	var token := operation
	_deadline = Time.get_ticks_msec() + transition_timeout_ms
	_player = player
	_home = player.get_parent()
	stream_anchor = player.global_position
	_return_transform = return_point.global_transform
	# Face away from the building on return, with a clear area in front.
	_return_transform.basis = building.global_basis * Basis(Vector3.UP, PI)
	var profile: StringName = building.get_meta("poi_interior_profile", &"bunker")
	if building is ModularMegashelter and StationLayout.supports(building.exterior_plan):
		# The floors stand in this world; the entrance is the door to the stairs below them.
		profile = &"megashelter_stairwell"
		id += ":stairs"
		seed_value = ("megashelter-link:v1:%d:megashelter_stairwell" % seed_value).sha256_text().substr(0, 15).hex_to_int()
		_return_transform.basis = return_point.global_basis
	active_id = id
	_route_stack.clear()
	active_title = str(building.get_meta("poi_title", "MAINTENANCE"))
	_status.text = "Preparing %s..." % active_title if show_transition_progress else ""
	await get_tree().process_frame
	if not _valid_operation(token): return
	var area := 1000.0
	if profile == &"megashelter" and building is ModularMegashelter:
		area = building.exterior_plan.get("floor_area", 0.0)
	await _load_interior(profile, seed_value, token, null, area)
	if token == operation and state == State.INDOOR:
		get_node("/root/Sfx").accent(&"enter", _player)

func _build_interior(room: PoiInterior, seed_value: int, saved: Dictionary, result: Dictionary) -> void:
	result.ok = await room.build(seed_value, saved)
	result.done = true

func _connect_interior_doors() -> void:
	interior.exit_door.entry_requested.connect(func(_actor: Node3D, _destination: StringName) -> void:
		leave.call_deferred())
	for door: PoiEntrance in interior.link_doors.values():
		door.entry_requested.connect(func(_actor: Node3D, destination: StringName) -> void:
			enter_link.call_deferred(destination))

func enter_link(destination: StringName) -> void:
	if busy or state != State.INDOOR or not is_instance_valid(interior): return
	if not interior.link_doors.has(destination) or not is_instance_valid(_player): return
	var child_id: String
	var title: String
	var seed_key: String
	var parent_seed := int(interior.layout.seed)
	if InteriorProfiles.is_stairwell(interior.profile_id):
		var entry: Dictionary = InteriorProfiles.STAIR_DESTINATIONS[destination]
		child_id = _stair_child_id(active_id, interior.profile_id, destination)
		title = entry.title
		if interior.profile_id == &"megashelter_stairwell" and destination == &"bunker":
			seed_key = "megashelter-link:v1:%d:%s" % [parent_seed, destination]
		else:
			seed_key = "bunker-link:v1:%d:%s" % [parent_seed, destination]
	elif destination == &"megashelter_stairwell":
		child_id = active_id + ":stairs"
		title = "STAIRWELL"
		seed_key = "megashelter-link:v1:%d:%s" % [parent_seed, destination]
	elif destination == &"bunker_stairwell":
		child_id = active_id + ":liminal-stairs"
		title = "STAIRWELL"
		seed_key = "bunker-link:v1:%d:%s" % [parent_seed, destination]
	else:
		return
	if not _player.enter_ui_mode(true): return
	var seed_value := seed_key.sha256_text().substr(0, 15).hex_to_int()
	var parent := {"id": active_id, "profile": interior.profile_id, "seed": parent_seed,
		"area": interior.exterior_area, "title": active_title, "return": interior.link_return_transforms[destination]}
	await _switch_interior(child_id, destination, seed_value, title)
	if state == State.INDOOR and active_id == child_id: _route_stack.append(parent)

func _stair_child_id(stair_id: String, profile: StringName, destination: StringName) -> String:
	if profile == &"megashelter_stairwell" and destination == &"bunker":
		return stair_id.trim_suffix(":stairs") + ":bunker"
	return stair_id + str(InteriorProfiles.STAIR_DESTINATIONS[destination].suffix)

func _switch_interior(id: String, profile: StringName, seed_value: int, title: String, at: Variant = null, area := 1000.0) -> void:
	busy = true
	state = State.LEAVING
	operation += 1
	var token := operation
	_deadline = Time.get_ticks_msec() + transition_timeout_ms
	_status.text = "Preparing %s..." % title if show_transition_progress else ""
	# Let deferred pickups/deaths settle before freezing this instance's manifest.
	await get_tree().process_frame
	if not _valid_operation(token): return
	_commit_interior_snapshot()
	# Keep the player and the last rendered source frame inside the source
	# World3D until the destination is ready. No outdoor simulation touches them.
	_retained_viewport = viewport
	_retained_interior = interior
	_retained_title = active_title
	_retained_viewport.process_mode = Node.PROCESS_MODE_DISABLED
	_retained_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport = null
	interior = null
	active_id = id
	active_title = title
	state = State.ENTERING
	await _load_interior(profile, seed_value, token, at, area)

func _load_interior(profile: StringName, seed_value: int, token: int, at: Variant = null, area := 1000.0) -> void:
	if not POIConfig.supported_interior(profile):
		cancel_transition("Unsupported interior profile")
		return
	viewport = SubViewport.new()
	viewport.name = "InteriorViewport"
	viewport.own_world_3d = true
	viewport.size = Vector2i(get_viewport().get_visible_rect().size)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	game_settings.register_viewport(viewport, true)
	interior = interior_factory.call() if interior_factory.is_valid() else PoiInterior.new()
	interior.instance_id = active_id
	interior.profile_id = profile
	interior.exterior_area = area
	interior.network = DispatchNetwork.find(get_parent())
	viewport.add_child(interior)
	var build_result := {"done": false, "ok": false}
	_build_interior(interior, seed_value, _saved_interior(profile), build_result)
	while not build_result.done and token == operation:
		await get_tree().process_frame
	if token != operation: return
	if not build_result.ok or not _valid_operation(token):
		cancel_transition("Interior could not be prepared")
		return
	_connect_interior_doors()
	_player.reparent(interior)
	_reset_player(interior.spawn_transform() if at == null else at)
	var sound_profile := InteriorProfiles.get_profile(profile)
	_room_reverb = sound_profile.reverb
	_room_tone = sound_profile.room_tone
	_stray_sounds = sound_profile.stray_sounds
	get_node("/root/Sfx").set_listener_viewport(viewport, _room_reverb, _room_tone, _stray_sounds)
	_play_door(DOOR_OPEN if at == null else DOOR_CLOSE)
	_display.texture = viewport.get_texture()
	_display.show()
	_release_retained_view()
	_player.exit_ui_mode(true)
	busy = false
	state = State.INDOOR
	var generator := get_parent().get_node_or_null("WorldGenerator")
	var entry_count: int = _entry_counts.get(active_id, 0) + 1
	_entry_counts[active_id] = entry_count
	interior.bind_player(_player as CharacterBody3D, generator.field if generator != null else null, seed_value, entry_count)
	if interior.station != null and interior.network != null: interior.network.arrive(interior.station.id)
	_status.text = ""
	print("POI ENTER: ", active_id, " rooms=", interior.rooms.size())

func _saved_interior(profile: StringName) -> Dictionary:
	var saved: Dictionary = saved_instances.get(active_id, {})
	if not InteriorProfiles.is_stairwell(profile) or not saved.get("layout") is Dictionary or saved.layout.has("stair_destination"):
		return saved
	# Preserve explored children from before stair destinations were saved.
	var legacy := &"bunker" if profile == &"megashelter_stairwell" else &"bunker_dark_column_hall"
	if saved_instances.has(_stair_child_id(active_id, profile, legacy)):
		saved = saved.duplicate(true)
		saved.layout.stair_destination = str(legacy)
	return saved

func leave() -> void:
	if busy or active_id.is_empty() or not is_instance_valid(_player) or not _player.enter_ui_mode(true):
		return
	if not _route_stack.is_empty():
		var parent: Dictionary = _route_stack.back()
		await _switch_interior(parent.id, parent.profile, parent.seed, parent.title, parent.return, parent.area)
		if state == State.INDOOR and active_id == parent.id: _route_stack.pop_back()
		return
	busy = true
	state = State.LEAVING
	operation += 1
	var token := operation
	_deadline = Time.get_ticks_msec() + transition_timeout_ms
	_status.text = "Returning to highway..." if show_transition_progress else ""
	# Capture after deferred deaths/pickups, so an exit cannot resurrect them.
	await get_tree().process_frame
	if not _valid_operation(token): return
	var landing: Variant = _safe_return_transform()
	if landing == null:
		_resume_indoor("Exterior exit blocked. Try again.")
		return
	_commit_interior_snapshot()
	_player.reparent(_home)
	_reset_player(landing)
	_clear_interior_view()
	_play_door(DOOR_CLOSE)
	print("POI EXIT: ", active_id)
	active_id = ""
	_route_stack.clear()
	_status.text = ""
	_player.exit_ui_mode(true)
	busy = false
	state = State.OUTDOOR

func _play_door(event: SoundEvent) -> void:
	get_node("/root/Sfx").play_at(event, _player.global_position + Vector3.UP)

func _safe_return_transform() -> Variant:
	var space := (_home as Node3D).get_world_3d().direct_space_state
	var collider := _player.get_node("CollisionShape3D") as CollisionShape3D
	# Carry the actual standing or crawling shape and offset into the query.
	var local_collision := _player.global_transform.affine_inverse() * collider.global_transform
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.exclude = [_player.get_rid()]
	query.collision_mask = _player.collision_mask
	var candidates: Array[Vector3] = []
	for distance in [0.0, 1.5, 3.0, 4.5]:
		candidates.append(_return_transform.origin - _return_transform.basis.z * distance)
	candidates.append(_return_transform.origin + Vector3.UP * 2.5)
	for candidate in candidates:
		var ray := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 3, candidate + Vector3.DOWN * 6, query.collision_mask, query.exclude)
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.dot(Vector3.UP) < cos(_player.floor_max_angle): continue
		candidate.y = hit.position.y + 0.05
		var landing := Transform3D(_return_transform.basis, candidate)
		query.transform = landing * local_collision
		if space.intersect_shape(query, 1).is_empty(): return landing
	return null

func _resume_indoor(reason: String) -> void:
	if is_instance_valid(_retained_interior):
		if is_instance_valid(viewport):
			if is_instance_valid(interior): interior.cancelled = true
			_retire_viewport(viewport, interior)
		viewport = _retained_viewport
		interior = _retained_interior
		active_id = interior.instance_id
		active_title = _retained_title
		_retained_viewport = null
		_retained_interior = null
		_retained_title = ""
		viewport.process_mode = Node.PROCESS_MODE_INHERIT
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_player.exit_ui_mode(true)
	state = State.INDOOR
	busy = false
	_status.text = reason

## The exterior keeps simulating while the dead player is in this interior.
func recovery_home(player: Node3D) -> Node3D:
	if state == State.INDOOR and not busy and player == _player:
		return _home as Node3D
	return null

func show_recovery_camera(exterior: bool) -> void:
	_display.visible = not exterior
	if exterior: get_node("/root/Sfx").set_listener_viewport(get_tree().root)
	else: get_node("/root/Sfx").set_listener_viewport(viewport, _room_reverb, _room_tone, _stray_sounds)

func return_to_print_bed(player: Node3D) -> void:
	# The death controller has already left the physical corpse inside.
	_commit_interior_snapshot()
	player.reparent(_home)
	_clear_interior_view()
	active_id = ""
	_route_stack.clear()
	_status.text = ""
	state = State.OUTDOOR

func _reset_player(at: Transform3D) -> void:
	_player.complete_world_transition(at)

func _valid_operation(token: int) -> bool:
	if token != operation: return false
	if not is_instance_valid(_player) or not is_instance_valid(_home) or _player.current_player_health <= 0:
		cancel_transition("Transition cancelled: player unavailable")
		return false
	return true

func cancel_transition(reason := "Transition cancelled") -> void:
	operation += 1
	last_error = reason
	# Once the player has entered, inventory and interior changes must survive
	# together even if death or a timeout interrupts the exit's deferred frame.
	if state == State.INDOOR or state == State.LEAVING:
		_commit_interior_snapshot()
	if is_instance_valid(_player) and is_instance_valid(_home):
		if _player.get_parent() != _home:
			var landing: Variant = _safe_return_transform()
			if landing == null:
				_resume_indoor(reason + ". Exterior landing blocked.")
				return
			_player.reparent(_home)
			_reset_player(landing)
		_player.exit_ui_mode(true)
	_clear_interior_view()
	active_id = ""
	_route_stack.clear()
	busy = false
	state = State.FAILED
	_status.text = reason

func _commit_interior_snapshot() -> void:
	# An entering build can be incomplete; keep its previous saved manifest.
	if active_id.is_empty() or not is_instance_valid(interior) or not is_instance_valid(interior.entities) or interior.layout.is_empty():
		return
	if interior.station != null: interior.station.leave_goods()
	saved_instances[active_id] = interior.snapshot()

func _clear_interior_view() -> void:
	get_node("/root/Sfx").set_listener_viewport(get_tree().root)
	_display.hide()
	_display.texture = null
	if is_instance_valid(interior): interior.cancelled = true
	# Retirement can await a native bake; detach active references immediately.
	if is_instance_valid(viewport): _retire_viewport(viewport, interior)
	viewport = null
	interior = null
	_release_retained_view()

func _release_retained_view() -> void:
	if is_instance_valid(_retained_viewport): _retire_viewport(_retained_viewport, _retained_interior)
	_retained_viewport = null
	_retained_interior = null
	_retained_title = ""

func _retire_viewport(retired: SubViewport, room: PoiInterior) -> void:
	for actor in retired.find_children("*", "RigidBody3D", true, false):
		if actor is Item: actor.begin_world_transfer()
	retired.process_mode = Node.PROCESS_MODE_DISABLED
	retired.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Let an in-flight native bake finish before releasing its geometry.
	if is_instance_valid(room) and is_instance_valid(room.navigation):
		var mesh := room.navigation.navigation_mesh
		while mesh != null and NavigationServer3D.is_baking_navigation_mesh(mesh):
			await get_tree().process_frame
	if is_instance_valid(retired): retired.queue_free()

func _exit_tree() -> void:
	operation += 1
	if is_instance_valid(interior): interior.cancelled = true
	if is_instance_valid(_retained_interior): _retained_interior.cancelled = true

func _process(_delta: float) -> void:
	_sync_settings_overlay()
	if busy:
		if Time.get_ticks_msec() >= _deadline:
			cancel_transition("Transition timed out; retry the entrance")
		elif not _valid_operation(operation):
			return
	if is_instance_valid(viewport):
		var size := Vector2i(get_viewport().get_visible_rect().size)
		if size != viewport.size:
			viewport.size = size

func _input(event: InputEvent) -> void:
	if is_instance_valid(viewport) and not busy:
		viewport.push_input(event, true)
		_sync_settings_overlay()
		if viewport.is_input_handled(): get_viewport().set_input_as_handled()

func _sync_settings_overlay() -> void:
	# The inner CanvasLayer 60 is composited through this root layer. Raise
	# the composite too, so outdoor HUD and transition messages cannot cover it.
	var settings_active: bool = is_instance_valid(viewport) and is_instance_valid(_player) and _player.get("settings_open") == true
	_layer.layer = 60 if settings_active else 20
	_status.visible = not settings_active
