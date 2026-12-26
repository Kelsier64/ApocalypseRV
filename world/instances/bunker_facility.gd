class_name BunkerFacility
extends Node
## The scheduler owns playback timing only. Fixtures live in room geometry.

const DEFAULT_SETTINGS := preload("res://world/instances/bunker_facility_settings.tres")
const Event := BunkerFacilityProp.Event

var settings: BunkerFacilitySettings = DEFAULT_SETTINGS
var sources: Array[BunkerFacilityProp] = []
var automatic := true
var _events: Dictionary[BunkerFacilityProp.Event, SoundEvent] = {}
var _rng := RandomNumberGenerator.new()
var _remaining := 0.0


func _ready() -> void:
	_rng.randomize()
	_reset_wait()
	var static_clip := settings.pa_static.duplicate() as AudioStreamWAV
	static_clip.loop_mode = AudioStreamWAV.LOOP_DISABLED
	var line := WordBank.tokenize(settings.broadcast_line)
	_events = {
		Event.FAN_START: _exterior(settings.fan),
		Event.FAN_STOP: _exterior(settings.fan_stop),
		Event.PA_STATIC: _clip(static_clip, settings.pa_static_db),
		Event.PA_BROADCAST: _clip(SupervisorVoice.opened(settings.broadcast_voice.compose(line, 0.07, 0.45)), settings.broadcast_db),
		Event.PIPE_KNOCK: _exterior(settings.pipe_knock),
		Event.FALL: _exterior(settings.fall),
	}


func _process(delta: float) -> void:
	if not automatic: return
	var camera: Camera3D = get_node("/root/Sfx").listener_camera()
	if not is_instance_valid(camera) or camera.get_viewport() != get_viewport(): return
	_remaining -= delta
	if _remaining > 0.0: return
	_reset_wait()
	var nearby := sources.filter(func(source: BunkerFacilityProp) -> bool:
		return is_instance_valid(source) and source.global_position.distance_to(camera.global_position) <= settings.source_radius)
	if nearby.is_empty(): return
	var source: BunkerFacilityProp = nearby[_rng.randi_range(0, nearby.size() - 1)]
	var events := Event.values().filter(func(event: BunkerFacilityProp.Event) -> bool: return source.allows(event))
	if not events.is_empty(): trigger(events[_rng.randi_range(0, events.size() - 1)], source)


func trigger(event: BunkerFacilityProp.Event, source: BunkerFacilityProp) -> bool:
	return is_instance_valid(source) and source in sources and source.trigger(event, _events[event], _loudness(event))


func _loudness(event: BunkerFacilityProp.Event) -> float:
	match event:
		Event.PA_STATIC, Event.PA_BROADCAST: return settings.speaker_loudness
		Event.PIPE_KNOCK: return settings.knock_loudness
		Event.FALL: return settings.fall_loudness
	return 0.0


## Broadcasts also read out how many units the supervisor still counts down here.
func report_units(count: int) -> void:
	var usual: AudioStream = _events[Event.PA_BROADCAST].samples[0]
	var line := WordBank.tokenize(settings.count_line % SupervisorVoice.digits(count))
	_events[Event.PA_BROADCAST].samples = [usual, SupervisorVoice.opened(settings.broadcast_voice.compose(line, 0.07, 0.45))]


func _reset_wait() -> void:
	_remaining = _rng.randf_range(settings.interval_seconds.x, settings.interval_seconds.y)


static func _exterior(event: SoundEvent) -> SoundEvent:
	var spatial := event.duplicate() as SoundEvent
	spatial.bus = &"Exterior"
	spatial.occlusion_by_position = false
	return spatial


static func _clip(sample: AudioStream, volume_db: float) -> SoundEvent:
	var event := SoundEvent.new()
	event.samples = [sample]
	event.bus = &"Exterior"
	event.occlusion_by_position = false
	event.volume_db = volume_db
	return event
