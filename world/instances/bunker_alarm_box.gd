class_name BunkerAlarmBox
extends StaticBody3D
## The switch for one floor's alarm. Pulling it is final, with or without power.

const SWITCH := preload("res://assets/audio/events/actions/switch.tres")
const LEVER_OFF := deg_to_rad(125.0)

var alarm: BunkerAlarm
@onready var lever: Node3D = $Lever
@onready var lamp: MeshInstance3D = $Lamp
@onready var glow: OmniLight3D = $Glow


func interaction_hint(_player: Node3D) -> String:
	return "Floor alarm is off" if alarm.disabled else "Hold to switch off floor alarm"


func interact_hold(player: Node3D) -> void:
	if alarm.disabled or player.get_player_mode() != player.PlayerMode.NORMAL or not player.can_use_hands(1): return
	alarm.disable()
	get_node("/root/Sfx").play(SWITCH, self, lever.position)
	create_tween().tween_property(lever, "rotation:x", LEVER_OFF, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## The state a saved floor comes back in.
func show_disabled() -> void:
	lever.rotation.x = LEVER_OFF


func _process(_delta: float) -> void:
	var on := alarm != null and alarm.powered and not alarm.disabled
	if on and alarm.remaining > 0.0: on = fposmod(alarm.remaining, 0.5) > 0.25
	lamp.material_override = BunkerAlarmSensor.lit_lens() if on else null
	glow.visible = on
