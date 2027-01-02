extends Node
## Only thrown or dislodged props pay for contact reporting. Use relative
## motion so a crate travelling on the RV floor does not scrape at road speed.
const SOFT := preload("res://assets/audio/events/actions/soft.tres")
const HARD := preload("res://assets/audio/events/actions/hard.tres")
const METAL := preload("res://assets/audio/events/actions/metal.tres")
const ROLL := preload("res://assets/audio/actions/roll.wav")
const DRAG := preload("res://assets/audio/actions/drag.wav")
var _impact: SoundEvent
var _motion: SoundLoop
var _incoming := Vector3.ZERO
var _level := 0.0
var _rolling := false
var _cooldown := 0.0


func _ready() -> void:
	var item := get_parent() as Item
	_impact = impact_for(item.scene_file_path)
	_incoming = item.linear_velocity
	item.max_contacts_reported = maxi(4, item.max_contacts_reported)


static func impact_for(path: String) -> SoundEvent:
	match path.get_file().get_basename():
		"corpse", "printed_player", "wheel", "bald_tire", "seat_cushion", "duct_tape", "gas_mask", "tire_patch_kit":
			return SOFT
		"oil_barrel", "propane_tank", "strike_dud", "gas_can", "gas_can_empty", "enamel_kettle", "field_pot", "field_ladle", "medical_tin", \
		"engine_standard", "engine_upgraded", "recovery_jack", "ground_anchor", "bent_steel_plate", "broken_pipe_elbow", \
		"canned_food", "canned_peaches", "industrial_valve", "old_exhaust_muffler", "rusted_brake_drum", \
		"scrap", "dented_paint_bucket", "alternator", "salvaged_motor", "empty_ammo_crate":
			return METAL
	if path.contains("/medical/") or path.contains("/food/"): return SOFT
	return HARD


func sample(state: PhysicsDirectBodyState3D) -> void:
	var impact := 0.0
	var speed := 0.0
	_cooldown -= state.step
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		var other := state.get_contact_collider_velocity_at_position(i)
		impact = maxf(impact, -(_incoming - other).dot(normal))
		speed = maxf(speed, (state.linear_velocity - other).slide(normal).length())
	_incoming = state.linear_velocity
	if impact > 1.0 and _cooldown <= 0.0:
		get_node("/root/Sfx").play(_impact, get_parent(), Vector3.ZERO, linear_to_db(clampf(impact/4.0, .2, 1.0)))
		_cooldown = .16
	_rolling = state.angular_velocity.length() > 2.0
	_level = smoothstep(.18, 2.6, speed)


func _physics_process(delta: float) -> void:
	var item := get_parent() as Item
	if item.sleeping or item.freeze or item.is_fixed: _level = 0.0
	if _motion == null:
		if _level < SoundLoop.SILENT_LEVEL: return
		_motion = SoundLoop.new()
		_motion.base_db = -22.0
		_motion.occlusion_by_position = true
		preload("res://assets/audio/attenuation/near.tres").apply(_motion)
		item.add_child(_motion)
	var sample_loop := ROLL if _rolling else DRAG
	if _motion.stream != sample_loop: _motion.stream = sample_loop
	_motion.set_level(_level, .7 + .5 * _level)
	_level = move_toward(_level, 0.0, delta * 12.0)
