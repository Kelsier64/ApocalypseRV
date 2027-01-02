extends CanvasLayer
## Owns one death's print order and the camera handoff. The station owns all work.
enum Phase { IDLE, DYING, RECORD, WATCHING, WAKING, FINAL_HOLD }
const RECIPE := CraftingStation.BODY
const PlayerVisual = preload("res://player/player_model_visual.gd")
const FALL_SECONDS := 1.5 ## The view stays open while the body comes down.
const DEATH_FADE_SECONDS := 1.5
const CRASH_FADE_SECONDS := 0.075
const SUDDEN_HOLD := 1.0 ## Least time from death to the record, for deaths that cut to black.
const RECORD_SECONDS := 6.2 ## The silent console; the print is ordered when it ends.
const REMARK_SECONDS := 0.9 ## Added when the record carries a remark.
const WAKE_SECONDS := 1.5
var phase := Phase.IDLE
var waking_in_printed_body := false
var _announce_wake := true
var station: CraftingStation
var job_id := ""
var observer: Camera3D
var exterior_layer: CanvasLayer
var exterior_shade: ColorRect
var exterior_status: Label
var interior: PoiInstanceManager
var attempted := false ## The order was placed, or nothing could take it.
## The final strike has closed this unit. Its next print is watched through the hit.
var condemned := false
var final_body: PrintedPlayerBody
## Nothing could print the next body, so the run is over.
var lost := false
## This death is shown from outside, so the view does not close.
var watched := false
var elapsed := 0.0
var _fall_seconds := FALL_SECONDS
var _death_fade_seconds := DEATH_FADE_SECONDS
var record := DeathConsole.new()
var remark := "" ## A line of its own on this death's record, set by whatever caused it.
var day_late := false ## This death's record waits a day for the fabricator.
var shade: ColorRect
var status: Label
var stalled := false
var wake_pitch := 0.0
var hidden_hud: Viewport
var crush := AudioStreamPlayer.new()
@onready var player: CharacterBody3D = get_parent()
@onready var game_settings := get_node("/root/GameSettings")

func _ready() -> void:
	crush.stream = preload("res://assets/audio/slender_speaker/crush.wav")
	crush.bus = &"Self"
	add_child(crush)
	crush.finished.connect(_finish_crush)
	layer = 55
	shade = ColorRect.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.material = ShaderMaterial.new()
	shade.material.shader = preload("res://player/body_recovery.gdshader")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status = Label.new()
	add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status.offset_top = -76
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_constant_override("outline_size", 5)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(record)
	hide()
	set_physics_process(false)

func begin(crash := false, sunk := false) -> void:
	reset()
	phase = Phase.DYING
	var lost_head: bool = not player.body_state.has_part(&"head")
	_death_fade_seconds = CRASH_FADE_SECONDS if crash else DEATH_FADE_SECONDS
	if lost_head: _death_fade_seconds = 0.0
	# A drowned body has already gone down with its view open.
	_fall_seconds = 0.0 if crash or lost_head or sunk else FALL_SECONDS
	show()
	_hide_hud(get_viewport())
	_set_shade(1.0 if lost_head else 0.0)
	set_physics_process(true)

func play_crush() -> void:
	if watched or phase != Phase.DYING or not shade.visible: return
	_self_only(true)
	_mute(false)
	crush.play()

func _finish_crush() -> void:
	_mute(not watched)
	_self_only(false)

## Every station of the world the player left its vehicle in, working or not.
func _stations() -> Array[Node]:
	interior = player.get_viewport().get_parent() as PoiInstanceManager
	if interior != null and interior.recovery_home(player) == null: interior = null
	var domain: Node3D = player if interior == null else interior.recovery_home(player)
	return get_tree().get_nodes_in_group(Groups.CRAFTING_STATIONS).filter(func(candidate: CraftingStation) -> bool:
		return not candidate.is_queued_for_deletion() and WorldEntities.same_world(domain, candidate))

func _find_station() -> void:
	station = null
	var candidates := _stations()
	var origin := player.global_position if interior == null else interior.stream_anchor
	var closest := INF
	for candidate: CraftingStation in candidates:
		var distance := candidate.global_position.distance_squared_to(origin)
		if distance < closest and candidate.craft_rejection_reason(RECIPE).is_empty():
			station = candidate
			closest = distance

## Why no body can be printed, as a key of TitleLog.BLOCKED. A station that only lacks something counts before a broken one.
func reprint_blocker() -> StringName:
	var blocker := &"fabricator"
	for candidate: CraftingStation in _stations():
		match candidate.craft_rejection_reason(RECIPE):
			"": return &"unfinished" # It could print, but the player gave the unit up.
			"Insufficient battery charge": blocker = &"power"
			"Insufficient materials": blocker = &"material"
	return blocker

func _place_order() -> void:
	attempted = true
	_find_station()
	if station != null:
		job_id = station.queue_recipe(RECIPE)
		if awaiting_print(): station.job_delivered.connect(_on_delivered)

func awaiting_print() -> bool:
	return not job_id.is_empty()

func _physics_process(delta: float) -> void:
	elapsed += delta
	match phase:
		Phase.DYING:
			if _death_fade_seconds > 0.0:
				_set_shade(smoothstep(_fall_seconds, _fall_seconds + _death_fade_seconds, elapsed))
			# A fallen body cuts straight to the record. The view only fades out when nothing can print.
			var closed := elapsed >= maxf(_fall_seconds + _death_fade_seconds, SUDDEN_HOLD)
			if not attempted and (closed or _fall_seconds > 0.0 and elapsed >= _fall_seconds):
				_find_station()
				if station != null: _start_record()
				elif closed:
					attempted = true
					if not condemned and _run_ends(): _lose()
		Phase.RECORD:
			record.show_at(elapsed)
			if record.finished():
				_place_order()
				if awaiting_print(): _start_watching()
				else: _abandon_print()
		Phase.WATCHING:
			_update_watch()
		Phase.WAKING:
			_set_shade(1.0 - smoothstep(.12, WAKE_SECONDS, elapsed))
			if waking_in_printed_body:
				player.camera.rotation.x = lerpf(wake_pitch, -.06, smoothstep(.7, WAKE_SECONDS, elapsed))
			if elapsed >= WAKE_SECONDS:
				if waking_in_printed_body and _announce_wake:
					player.health_bar.feed.push("LNK", "Unit restored.")
				reset()

func _start_record() -> void:
	phase = Phase.RECORD
	elapsed = 0.0
	_set_shade(1.0)
	var network := DispatchNetwork.find(player)
	var unit := DispatchNetwork.unit
	record.play(DeathLog.reprint(unit, unit, network.deaths if network != null else 1, RECORD_SECONDS, remark, REMARK_SECONDS if not remark.is_empty() else 0.0, day_late, network != null and network.under_strike()))
	record.visible = not watched

func _start_watching() -> void:
	record.stop()
	if not is_instance_valid(station) or not station.is_inside_tree():
		_abandon_print()
		return
	observer = Camera3D.new()
	observer.fov = 64.0
	observer.near = .035
	observer.cull_mask = (player.camera.cull_mask | PlayerVisual.FULL_BODY_LAYER) & ~PlayerVisual.LOCAL_VIEW_LAYER
	station.add_child(observer)
	# Pick the clearest fixed side of the bed, including inside a narrow RV.
	var focus := station.spawn_marker.global_position + station.global_basis.y * .58
	var space := station.get_world_3d().direct_space_state
	var best_distance := -1.0
	for offset: Vector3 in [Vector3(1.1, .48, -2.25), Vector3(-1.1, .48, -2.25), Vector3(2.25, .42, -.65), Vector3(-2.25, .42, -.65), Vector3(1.3, .48, 2.1)]:
		var end := focus + station.global_basis * offset
		var ray := PhysicsRayQueryParameters3D.create(focus, end, 1, [station.get_rid()])
		var hit := space.intersect_ray(ray)
		var distance := focus.distance_to(hit.position if not hit.is_empty() else end)
		if distance > best_distance:
			best_distance = distance
			observer.global_position = focus + (end - focus).normalized() * maxf(.12, distance - .12)
		if hit.is_empty(): break
	observer.look_at(focus, station.global_basis.y)
	player.controls.take_view(observer)
	if is_instance_valid(interior):
		exterior_layer = CanvasLayer.new()
		exterior_layer.layer = layer
		interior.add_child(exterior_layer)
		exterior_shade = shade.duplicate()
		exterior_status = status.duplicate()
		exterior_layer.add_child(exterior_shade)
		exterior_layer.add_child(exterior_status)
		_hide_hud(station.get_viewport())
		interior.show_recovery_camera(true)
	phase = Phase.WATCHING
	elapsed = 0.0

func _update_watch() -> void:
	if not is_instance_valid(station) or not station.is_inside_tree():
		_abandon_print()
		return
	var index := 0
	while index < station.jobs.size() and station.jobs[index].id != job_id: index += 1
	if index == station.jobs.size():
		_abandon_print()
		return
	var reason := station.work_blockage if station.can_operate() else "Workstation unavailable"
	stalled = not reason.is_empty()
	if stalled:
		status.text = reason
		if not condemned: status.text += "   ·   [E] " + ("Give up this unit" if _run_ends() else "Revive near remains")
	elif index > 0:
		status.text = "Body queued   ·   %d ahead" % index
	else:
		status.text = ""
	if is_instance_valid(exterior_status): exterior_status.text = status.text
	var closing := 0.0
	if index == 0 and not stalled and not condemned:
		closing = 1.0 - smoothstep(0.0, .35, station.jobs[0].remaining)
	_set_shade(maxf(1.0 - smoothstep(0.0, .45, elapsed), closing))

func _input(event: InputEvent) -> void:
	if player.controls.is_local(): take_input(event)

func take_input(event: InputEvent) -> void:
	if phase == Phase.WATCHING and stalled and not condemned and event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		if _run_ends(): _lose()
		else: _abandon_print()

func _abandon_print() -> void:
	_release_order()
	_end_observation()
	record.stop()
	phase = Phase.DYING
	elapsed = maxf(_fall_seconds + _death_fade_seconds, SUDDEN_HOLD)
	# Another order is placed if anything can still print. Otherwise the run is lost.
	if not condemned and _run_ends(): attempted = false
	_set_shade(1.0)
	player.controls.take_view(player.camera)

## Only worlds with a dispatch network can lose a unit.
func _run_ends() -> bool:
	return DispatchNetwork.find(player) != null

func _lose() -> void:
	lost = true
	attempted = true
	_release_order()
	_set_shade(1.0)
	RunEnding.begin(player, player.death_cause)

func _on_delivered(id: String, item: Item) -> void:
	if id != job_id or not item is PrintedPlayerBody: return
	var body := item as PrintedPlayerBody
	if condemned:
		final_body = body
		station.strike_hold = CraftingStation.StrikeHold.COMPLETE
		job_id = ""
		phase = Phase.FINAL_HOLD
		status.text = ""
		if is_instance_valid(exterior_status): exterior_status.text = ""
		_set_shade(0.0)
		return
	var target := body.controller_pose(player)
	var remote := not WorldEntities.same_world(player, body)
	if not player.is_player_dead or not player.ragdoll_control.active or (remote and (not is_instance_valid(interior) or interior.recovery_home(player) == null)) or not body._destination_clear(player, target):
		_abandon_print()
		return
	var manager := interior
	var nozzle := station.get_node("Details/Gantry/Carriage/Head") as Node3D
	var look_target := nozzle.global_position
	_release_order()
	_end_observation()
	player._leave_dead_body()
	if remote: manager.return_to_print_bed(player)
	_take_body(body, target, look_target)


func _take_body(body: PrintedPlayerBody, target: Transform3D, look_target: Vector3) -> void:
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	player.global_transform = target
	player._finish_respawn(body.crouching)
	waking_in_printed_body = true
	body.attach_controller_to_floor(player, target, body.linear_velocity)
	var direction: Vector3 = look_target - player.camera.global_position
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.camera.rotation.x = clampf(atan2(direction.y, Vector2(direction.x, direction.z).length()), -.85, .85)
	wake_pitch = player.camera.rotation.x
	player.reset_physics_interpolation()
	body.queue_free()

## Both views are exterior, including when death happened in a separate World3D.
func hold_for_final_impact() -> void:
	phase = Phase.FINAL_HOLD
	watched = true
	status.text = ""
	if is_instance_valid(exterior_status): exterior_status.text = ""
	_set_shade(0.0)

## Put the completed body on the player's ragdoll at impact, without waking the controller.
func take_final_body() -> bool:
	if not is_instance_valid(final_body): return false
	var body := final_body
	var target := body.controller_pose(player)
	var remote := not WorldEntities.same_world(player, body)
	var manager := interior
	if remote and (not is_instance_valid(manager) or manager.recovery_home(player) == null): return false
	final_body = null
	_release_order()
	_end_observation()
	player._leave_dead_body()
	if remote:
		player.camera.clear_current(false)
		manager.return_to_print_bed(player)
	_hide_hud(get_viewport())
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	player._start_printed_ragdoll(target, body.crouching, body.linear_velocity)
	body.queue_free()
	return true

func wake_on_bed(rv: Chassis, announce := true) -> void:
	var bed: CraftingStation = rv.get_node("CraftingStation")
	var body := bed._spawn_item(PrintedPlayerBody.SCENE, {}, 0.0, false, 0, 0) as PrintedPlayerBody
	if body == null: body = bed._spawn_item(PrintedPlayerBody.SCENE, {}, 0.0, true, 0, 0) as PrintedPlayerBody
	if body == null:
		push_error("FAIL: no room on the print bed: " + bed.last_error)
		return
	var target := body.controller_pose(player)
	var nozzle: Vector3 = (bed.get_node("Details/Gantry/Carriage/Head") as Node3D).global_position
	_take_body(body, target, nozzle)
	_announce_wake = announce

func wake() -> void:
	_hide_hud(get_viewport())
	phase = Phase.WAKING
	elapsed = 0.0
	show()
	set_physics_process(true)
	_set_shade(1.0)

func _set_shade(closure: float) -> void:
	if watched: closure = 0.0
	shade.visible = closure > .001
	if is_instance_valid(exterior_shade): exterior_shade.visible = shade.visible
	shade.material.set_shader_parameter("closure", closure)
	var silent := phase == Phase.RECORD or (phase == Phase.DYING and _death_fade_seconds == 0.0)
	_mute(silent and not watched)
	if DisplayServer.get_name() != "headless":
		player.injury_effects.set_consciousness_muffle(0.0 if silent else closure)

func _release_order() -> void:
	if is_instance_valid(station):
		if station.job_delivered.is_connected(_on_delivered): station.job_delivered.disconnect(_on_delivered)
		if awaiting_print() and station.is_inside_tree() and not station.is_queued_for_deletion(): station.cancel_job(job_id)
	station = null
	job_id = ""

func _end_observation() -> void:
	if is_instance_valid(observer): observer.queue_free()
	observer = null
	if is_instance_valid(exterior_layer):
		exterior_layer.hide()
		exterior_layer.queue_free()
		exterior_layer = null
		exterior_shade = null
		exterior_status = null
	if is_instance_valid(interior) and not watched:
		interior.show_recovery_camera(false)
		if is_inside_tree(): _hide_hud(get_viewport())
	interior = null
	stalled = false
	status.text = ""

## The mix and the HUD here belong to the player at this machine.
func _mute(muted: bool) -> void:
	if player.controls.is_local(): game_settings.set_temporary_master_mute(self, muted)

func _self_only(alone: bool) -> void:
	if player.controls.is_local(): game_settings.set_self_only(self, alone)

func _hide_hud(view: Viewport) -> void:
	if not player.controls.is_local(): return
	if hidden_hud == view: return
	if is_instance_valid(hidden_hud) and hidden_hud.is_inside_tree(): HUDVisibility.set_cinematic(hidden_hud, false)
	hidden_hud = view
	if view != null: HUDVisibility.set_cinematic(view, true)

func reset() -> void:
	final_body = null
	remark = ""
	day_late = false
	crush.stop()
	_self_only(false)
	_release_order()
	_end_observation()
	_hide_hud(null)
	record.stop()
	if phase != Phase.IDLE and is_instance_valid(player.injury_effects):
		player.injury_effects.set_consciousness_muffle(0.0)
	_mute(false)
	phase = Phase.IDLE
	attempted = false
	waking_in_printed_body = false
	_announce_wake = true
	elapsed = 0.0
	hide()
	set_physics_process(false)

func _exit_tree() -> void:
	if phase != Phase.IDLE: reset()
