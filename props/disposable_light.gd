extends Item
class_name DisposableLight

const FLARE := "res://props/lighting/road_flare.tscn"
const LIGHTSTICK := "res://props/lighting/chemical_lightstick.tscn"
const FLARE_SECONDS := 90.0
const LIGHTSTICK_SECONDS := 600.0

var _hiss: SoundLoop
@export var glowing_material: Material
@onready var emitter: OmniLight3D = $Emitter
@onready var glow_surface: MeshInstance3D = $GlowSurface

static func burn_seconds(path: String) -> float:
	match path:
		FLARE: return FLARE_SECONDS
		LIGHTSTICK: return LIGHTSTICK_SECONDS
	return 0.0

static func lit_flare(record: Dictionary) -> bool:
	return record.get("scene_path") == FLARE and record.get("state", {}).get("enabled", false)

static func advance_record(record: Dictionary, delta: float) -> void:
	var duration := burn_seconds(record.get("scene_path", ""))
	if duration <= 0.0: return
	var state: Dictionary = record.state
	if state.get("enabled", false) and state.condition > 0.0:
		state.condition = _remaining_condition(state.condition, delta, duration)

static func _remaining_condition(current: float, delta: float, duration: float) -> float:
	var remaining := current - 100.0 * delta / duration
	return remaining if remaining > 0.000001 else 0.0

func _ready() -> void:
	super._ready()
	availability_changed.connect(_update_light)
	_update_light()

func restore_item_state(state: Dictionary) -> void:
	super.restore_item_state(state)
	enabled = bool(state.get("enabled", false))
	_update_light()

func activation_hint() -> String:
	if enabled or condition <= 0.0: return ""
	return "Ignite flare" if scene_file_path == FLARE else "Snap lightstick"

func show_record(state: Dictionary) -> void:
	enabled = bool(state.get("enabled", false))
	condition = float(state.condition)
	_update_light(true)

func pickup(player: Node3D) -> String:
	var lit := scene_file_path == FLARE and enabled
	var result := super.pickup(player)
	return "Road Flare burned out" if lit and is_queued_for_deletion() else result

func _physics_process(delta: float) -> void:
	condition = _remaining_condition(condition, delta, burn_seconds(scene_file_path))
	if condition > 0.0:
		if _hiss != null: _hiss.set_level(1.0)
		return
	_update_light()
	if scene_file_path == FLARE:
		hide()
		_destroy_equipment()

func _update_light(carried := false) -> void:
	if not is_node_ready(): return
	var lit := enabled and condition > 0.0
	emitter.visible = lit and not is_being_placed
	if scene_file_path == FLARE and emitter.visible and (not presentation_only or carried):
		if _hiss == null:
			_hiss = SoundLoop.new()
			_hiss.stream = preload("res://assets/audio/actions/flare.wav")
			_hiss.base_db = -24.0
			_hiss.occlusion_by_position = true
			preload("res://assets/audio/attenuation/near.tres").apply(_hiss)
			add_child(_hiss)
		_hiss.set_level(1.0)
	elif _hiss != null:
		_hiss.stop()
	if not is_being_placed:
		glow_surface.material_override = glowing_material if lit else null
	set_physics_process(lit and not presentation_only)
