class_name BunkerFacilityProp
extends StaticBody3D
## Each cue comes from the fixture that performs the corresponding motion.

enum Kind { FAN, SPEAKER, PIPE }
enum Event { FAN_START, FAN_STOP, PA_STATIC, PA_BROADCAST, PIPE_KNOCK, FALL }

const FAN_SPEED := 17.0
## Seconds for the heavy rotor to reach speed, and to coast to rest.
const SPIN_UP := 1.2
const SPIN_DOWN := 2.2

@export var kind: Kind
var fan_running := false
var leak: BunkerDrip
var _busy := false
var _loudness := 0.0 # Of the cue that is playing, for whatever listens.
var _fan_speed := 0.0
var _motor: SoundLoop


func _ready() -> void:
	set_process(false)
	if kind == Kind.PIPE:
		var floor_offset: float = get_meta(&"room_floor_offset", -float(get_meta(&"mount_height")))
		$Puddle.position.y = floor_offset + 0.01
		$Impact.position.y = floor_offset + 0.015
		# The pipe drips on its own time, whatever the scheduler plays.
		leak = BunkerDrip.new()
		leak.name = "Leak"
		leak.position = $Outlet.position
		leak.drop = $Outlet.position.y - $Impact.position.y
		leak.landed.connect($Puddle.drip)
		add_child(leak)


func _process(delta: float) -> void:
	$Rotor.rotate_z(_fan_speed * delta)
	_sync_motor()


func _sync_motor() -> void:
	if _motor == null:
		if _fan_speed == 0.0: return
		_motor = SoundLoop.new()
		_motor.bus = &"Exterior"
		_motor.base_db = -17.0
		_motor.stream = preload("res://assets/audio/bunker_hazards/fan.wav")
		preload("res://assets/audio/attenuation/near.tres").apply(_motor)
		add_child(_motor)
		_motor.position = $Rotor.position
	var fraction := _fan_speed / FAN_SPEED
	_motor.set_level(fraction, lerpf(.46, 1.0, fraction))


## Keep the clamp, drip and puddle volume clear from the mount to the floor.
func drop_clearance(pose: Transform3D) -> AABB:
	var height: float = get_meta(&"mount_height")
	return pose * AABB(Vector3(-0.24, -height + 0.02, 0), Vector3(0.48, height, 0.47))


func allows(event: Event) -> bool:
	if _busy: return false
	match kind:
		Kind.FAN: return event == (Event.FAN_STOP if fan_running else Event.FAN_START)
		Kind.SPEAKER: return event in [Event.PA_STATIC, Event.PA_BROADCAST]
		Kind.PIPE: return event in [Event.PIPE_KNOCK, Event.FALL]
	return false


## Starting pose for the playground so either transition can be cued on demand.
func prepare_fan(running: bool) -> bool:
	if kind != Kind.FAN or _busy: return false
	fan_running = running
	_fan_speed = FAN_SPEED if running else 0.0
	_sync_motor()
	set_process(running)
	return true


func trigger(event: Event, sound: SoundEvent, loudness := 0.0) -> bool:
	if not allows(event): return false
	_busy = true
	_loudness = loudness
	var motion := create_tween()
	match event:
		Event.FAN_START, Event.FAN_STOP:
			fan_running = event == Event.FAN_START
			set_process(true)
			_play(sound, $Rotor.position)
			motion.tween_property(self, "_fan_speed", FAN_SPEED if fan_running else 0.0, SPIN_UP if fan_running else SPIN_DOWN)
			motion.finished.connect(func():
				_sync_motor()
				set_process(fan_running))
		Event.PA_STATIC, Event.PA_BROADCAST:
			$Activity.show()
			_play(sound, $Activity.position)
			motion.tween_interval(sound.samples[0].get_length())
			motion.tween_callback($Activity.hide)
		Event.PIPE_KNOCK:
			$Collar.position.y = 0.10
			_play(sound, $Collar.position)
			motion.tween_property($Collar, "position:y", 0.04, 0.09)
			motion.tween_property($Collar, "position:y", 0.07, 0.11)
		Event.FALL:
			_fall(motion, $Clamp, sound, 1.8)
	motion.finished.connect(func(): _busy = false)
	return true


func _fall(motion: Tween, visual: MeshInstance3D, sound: SoundEvent, linger: float) -> void:
	var outlet: Vector3 = $Outlet.position
	var impact: Vector3 = $Impact.position
	visual.position = outlet
	visual.show()
	var fall_time := sqrt(2.0 * (outlet.y - impact.y) / 9.8)
	motion.tween_property(visual, "position", impact, fall_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	motion.tween_callback(_play.bind(sound, impact))
	motion.tween_interval(linger)
	motion.tween_callback(visual.hide)


func _play(sound: SoundEvent, at: Vector3) -> void:
	get_node("/root/Sfx").play(sound, self, at)
	var noise := IndoorNoise.at(self)
	if noise != null: noise.emit_building(to_global(at), _loudness, true)
