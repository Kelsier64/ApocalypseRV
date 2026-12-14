class_name BunkerGenerator
extends StaticBody3D

signal started

const SUPPLIES := {
	"res://props/battery.tscn": "Insert battery",
	"res://props/battery_large.tscn": "Insert battery",
	"res://props/gas_can.tscn": "Pour gasoline",
}

var running := false
@onready var motor := SoundLoop.new()
@onready var starter: AudioStreamPlayer3D = $Starter
@onready var sfx := get_node("/root/Sfx")

func _ready() -> void:
	SoundAttenuation.set_level_db(starter, starter.volume_db)
	motor.bus = &"Exterior"
	motor.stream = preload("res://assets/audio/bunker_hazards/generator.wav")
	motor.position = starter.position
	motor.base_db = -18.0
	motor.unit_size = 1.7
	motor.max_distance = 10.0
	add_child(motor)

func _process(_delta: float) -> void:
	# Restored power resumes the motor without another start or AI noise.
	if not running:
		if motor.playing: motor.stop()
		return
	var camera: Camera3D = sfx.listener_camera()
	if not camera or not sfx.listening_to(self) \
			or camera.global_position.distance_to(motor.global_position) >= motor.max_distance:
		motor.set_level(0.0)
		return
	var blend := 1.0
	if starter.playing:
		blend = smoothstep(.48, .98, starter.get_playback_position() / starter.stream.get_length())
	motor.set_level(blend, lerpf(.82, 1.0, blend))

func interaction_hint(player: Node3D) -> String:
	if running: return "Generator running"
	return SUPPLIES.get(player.inventory.active_item().get("scene_path", ""), "Hold a battery or a full gasoline can")

func interact(player: Node3D) -> void:
	if running or player.get_player_mode() != player.PlayerMode.NORMAL: return
	var item: Dictionary = player.inventory.active_item()
	if not SUPPLIES.has(item.get("scene_path", "")): return
	if not player.can_use_hands(2 if item.is_large else 1): return
	player.consume_active_item()
	running = true
	starter.play()
	started.emit()
