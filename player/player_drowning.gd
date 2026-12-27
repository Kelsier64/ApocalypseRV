extends CanvasLayer
## Falling into deep water: control goes, the view sinks, and the player dies.
## The murk follows the camera, so it stays over the death view as well.

const SETTINGS = BunkerHazard.SETTINGS
const SPLASH := preload("res://assets/audio/events/player/step_water.tres")
const SPLASH_GAIN_DB := 11.0
## Choking on the water, heard from inside the head and so past the muffle.
const CHOKES := [preload("res://assets/audio/bunker_hazards/drown_a.wav"), preload("res://assets/audio/bunker_hazards/drown_b.wav")]
const CHOKE_DB := -5.0
const DRAG := 14.0
const MURK := Color(0.032, 0.046, 0.034, 0.74)
var active := false
var elapsed := 0.0
var _murk := ColorRect.new()
var _choke := AudioStreamPlayer.new()
@onready var player: CharacterBody3D = get_parent()


func _ready() -> void:
	# Over the world, under the HUD.
	layer = -1
	_murk.color = MURK
	_murk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_murk)
	_murk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_murk.hide()
	_choke.bus = &"Self"
	_choke.volume_db = CHOKE_DB
	add_child(_choke)


## Returns true while the water owns the body's movement.
func advance(delta: float) -> bool:
	if not active or player.god_mode:
		var feet: Vector3 = player.feet_position()
		var flood := _flood_at(feet)
		if player.god_mode:
			reset()
			if flood != null and flood.swallows(flood.to_local(feet)):
				var shore: Vector3 = player.ragdoll_control.standing_near(feet)
				# If all nearby landings are obstructed, surface with movement still free.
				if not shore.is_finite():
					shore = player.global_position + Vector3.UP * (flood.global_position.y - feet.y)
				player.global_position = shore
				player.velocity.y = 0.0
				player.reset_physics_interpolation()
			return false
		if flood == null or not flood.swallows(flood.to_local(feet)): return false
		_begin()
	elapsed += delta
	player.velocity = player.velocity.move_toward(Vector3.DOWN * SETTINGS.sink_speed, DRAG * delta)
	player.move_and_slide()
	if elapsed >= SETTINGS.drown_seconds:
		player.blame("drowning")
		player.kill_from(player.DeathReason.DROWNING)
	return true


func reset() -> void:
	active = false
	elapsed = 0.0


func _begin() -> void:
	active = true
	elapsed = 0.0
	player.close_settings()
	if player.in_ui_mode: player.exit_ui_mode()
	player.consumables.cancel()
	player.weapon.cancel_actions()
	player.cancel_equipment_placement()
	player.released_carrier_velocity = Vector3.ZERO
	get_node("/root/Sfx").play(SPLASH, player, Vector3.ZERO, SPLASH_GAIN_DB)


func _process(_delta: float) -> void:
	var camera: Camera3D = player.camera
	var under := false
	if camera.is_current():
		var flood := _flood_at(camera.global_position)
		under = flood != null and flood.submerged(flood.to_local(camera.global_position))
	if under and DisplayServer.get_name() != "headless":
		player.injury_effects.set_consciousness_muffle(1.0)
	elif _murk.visible and not player.is_player_dead:
		player.injury_effects.set_consciousness_muffle(0.0)
	if under and not _murk.visible:
		_choke.stream = CHOKES.pick_random()
		_choke.play()
	elif not under: _choke.stop()
	_murk.visible = under


func _flood_at(point: Vector3) -> BunkerFlood:
	var interior := player.get_parent() as PoiInterior
	return interior.flood_at(point) if interior != null else null
