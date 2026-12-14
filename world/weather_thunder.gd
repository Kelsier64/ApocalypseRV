extends AudioStreamPlayer
class_name WeatherThunder
## Presentation time is real play time, independent of accelerated weather and sleep.
const HEAVY_RAIN := 1.5
const FLASH_DURATION := 0.32
const FLASH_COLOR := Color("e2eaff")
const INTERVAL := Vector2(16.0, 38.0)
const SOUND_DELAY := Vector2(0.8, 3.6)
var rng := RandomNumberGenerator.new()
var flash := 0.0
var next_strike := INF
var _flash_age := FLASH_DURATION
var _strength := 0.0
var _sound_in := INF
var _gain_db := 0.0


func initialize(world_seed: int) -> void:
	rng.seed = world_seed ^ 0x5448554E444552
	stream = preload("res://assets/audio/weather/thunder_roll.wav")
	bus = &"Rain"


## Leave time for the preceding roll when replayed from the playground.
func replay() -> void:
	next_strike = 1.0
	if is_finite(_sound_in):
		next_strike += _sound_in + stream.get_length() / pitch_scale
	elif playing:
		next_strike += maxf(0.0, stream.get_length() - get_playback_position()) / pitch_scale


func advance(delta: float, rainfall: float, shelter: float) -> void:
	if delta <= 0.0: return
	# A roll already travelling from a strike can arrive as the rain lets up.
	volume_db = _gain_db - 10.0 * shelter
	if is_finite(_sound_in):
		_sound_in -= delta
		if _sound_in <= 0.0:
			_sound_in = INF
			play()
	_flash_age += delta
	if rainfall < HEAVY_RAIN:
		next_strike = INF
	else:
		if not is_finite(next_strike):
			next_strike = rng.randf_range(4.0, 10.0)
		next_strike -= delta
		if next_strike <= 0.0:
			var distance := rng.randf()
			_flash_age = 0.0
			_strength = lerpf(0.95, 0.42, distance)
			_sound_in = lerpf(SOUND_DELAY.x, SOUND_DELAY.y, distance)
			_gain_db = lerpf(-2.0, -9.0, distance)
			pitch_scale = rng.randf_range(0.88, 1.06)
			next_strike = rng.randf_range(INTERVAL.x, INTERVAL.y)
	flash = _strength * pow(1.0 - clampf(_flash_age / FLASH_DURATION, 0.0, 1.0), 2.0)
