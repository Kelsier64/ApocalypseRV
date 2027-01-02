extends Node3D
class_name WeatherThunder
## Lightning and thunder in heavy rain. Presentation only: it never touches the
## weather, its RNG or the monsters. Time is real play time, independent of
## accelerated weather and sleep.
const HEAVY_RAIN := 1.5
const FLASH_COLOR := Color("e2eaff")
## Longest flash. A strike blinks at most three times, inside the usual limit for
## photosensitive players of three flashes in any second.
const FLASH_DURATION := 0.7
const FIRST_STRIKE := Vector2(4.0, 10.0)
## Strikes come in bursts from one side of the sky, with long lulls between.
const BURST_STRIKES := Vector2i(2, 5)
const BURST_GAP := Vector2(2.5, 9.0)
const LULL := Vector2(45.0, 120.0)
const BURST_SPREAD := 0.6
## Distance runs from 0 overhead to 1 at the edge of the storm.
const DISTANCE_SPREAD := 0.2
const NEAR := 0.22
const SOUND_DELAY := Vector2(0.35, 6.5)
const LOUDNESS := Vector2(2.0, -4.0)
## The middle take is mastered louder than the others; close strikes stay on top.
const MIDDLE_TRIM_DB := -5.0
const SHELTER_DB := -10.0
## How far a full flash takes the whole sky and haze toward its color.
const SKY_SHARE := 0.4
const AMBIENT_ENERGY := 0.22
const LIGHT_ENERGY := 1.9
## Cloud light around the strike; a bright day sky needs less, or it hides the channel.
const NIGHT_GLOW := 1.0
const DAY_GLOW := 0.4
const BOLT_ENERGY := 5.0
const NEAR_TAKES: Array[AudioStream] = [preload("res://assets/audio/weather/thunder_near_a.wav"), preload("res://assets/audio/weather/thunder_near_b.wav")]
const MIDDLE_TAKES: Array[AudioStream] = [preload("res://assets/audio/weather/thunder_roll.wav")]
const FAR_TAKES: Array[AudioStream] = [preload("res://assets/audio/weather/thunder_far_a.wav"), preload("res://assets/audio/weather/thunder_far_b.wav"), preload("res://assets/audio/weather/thunder_far_c.wav")]
const VOICES := 4

var rng := RandomNumberGenerator.new()
## Brightness of the strike now, 0 to 1.
var flash := 0.0
var next_strike := INF
var replica := false
var bolt := LightningBolt.new()
var light := DirectionalLight3D.new()
var _strength := 0.0
var _nearness := 0.0
var _flash_age := FLASH_DURATION
## Return strokes of the current flash: start, length, share of its brightness.
var _strokes: Array[Vector3] = []
var _burst_left := 0
var _burst_bearing := 0.0
var _burst_distance := 0.0
var _replayed := Vector2.INF
## Thunder on its way: seconds left, bearing, distance.
var _travelling: Array[Vector3] = []
var _rolls: Array[Dictionary] = []


func _init() -> void:
	light.name = "LightningLight"
	light.light_color = FLASH_COLOR
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	light.directional_shadow_max_distance = 90.0
	light.visible = false
	add_child(light)
	add_child(bolt)
	for i in range(VOICES):
		var spatial := AudioStreamPlayer3D.new()
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		spatial.attenuation_filter_cutoff_hz = 20500.0
		spatial.panning_strength = 0.7
		# Heard from an interior, which has its own 3D world, it has no direction.
		var flat := AudioStreamPlayer.new()
		for voice: Node in [spatial, flat]:
			voice.bus = &"Rain"
			add_child(voice)
		_rolls.append({"spatial": spatial, "flat": flat, "bearing": 0.0, "gain": 0.0})


func initialize(world_seed: int) -> void:
	rng.seed = world_seed ^ 0x5448554E444552


## Playground: one strike a second from now, leaving the natural order after it.
func replay(bearing: float, distance: float) -> void:
	_replayed = Vector2(bearing, distance)
	next_strike = 1.0


func rolling() -> bool:
	return _rolls.any(func(roll: Dictionary) -> bool: return roll.spatial.playing or roll.flat.playing)


func advance(delta: float, rainfall: float, shelter: float) -> void:
	if delta <= 0.0: return
	_advance_sound(delta, shelter)
	_flash_age += delta
	# The host supplies the bolt; the listener still hears its thunder locally.
	if not replica:
		if rainfall < HEAVY_RAIN:
			next_strike = INF
			_burst_left = 0
		else:
			if not is_finite(next_strike): next_strike = rng.randf_range(FIRST_STRIKE.x, FIRST_STRIKE.y)
			next_strike -= delta
			if next_strike <= 0.0: _strike_next()
	flash = 0.0
	for stroke in _strokes:
		if _flash_age < stroke.x: continue
		flash = maxf(flash, stroke.z * pow(1.0 - minf((_flash_age - stroke.x) / stroke.y, 1.0), 2.0))
	flash *= _strength


## After the clock has set this frame's haze. Fog hides the channel, not the glow.
func present(environment: Environment, fog: float, daylight: float) -> void:
	bolt.light(flash * lerpf(NIGHT_GLOW, DAY_GLOW, daylight), flash * BOLT_ENERGY * (1.0 - clampf(fog / WorldWeather.FOG_MEDIUM, 0.0, 1.0)), FLASH_COLOR, environment)
	# Without shadows it would shine through roofs, so far strikes cast no light.
	light.light_energy = flash * _nearness * LIGHT_ENERGY
	light.visible = light.light_energy > 0.0


func _strike_next() -> void:
	if _replayed.is_finite():
		_strike(_replayed.x, _replayed.y)
		_replayed = Vector2.INF
	else:
		if _burst_left <= 0:
			_burst_left = rng.randi_range(BURST_STRIKES.x, BURST_STRIKES.y)
			_burst_bearing = rng.randf_range(0.0, TAU)
			_burst_distance = rng.randf_range(0.1, 1.0)
		_burst_left -= 1
		_strike(_burst_bearing + rng.randf_range(-BURST_SPREAD, BURST_SPREAD), clampf(_burst_distance + rng.randf_range(-DISTANCE_SPREAD, DISTANCE_SPREAD), 0.0, 1.0))
	var pause := BURST_GAP if _burst_left > 0 else LULL
	next_strike = rng.randf_range(pause.x, pause.y)


func _strike(bearing: float, distance: float) -> void:
	Coop.tell(get_parent(), &"show_lightning", [bearing, distance, rng.state])
	show_strike(bearing, distance, rng.state)


func show_strike(bearing: float, distance: float, seed_state: int) -> void:
	rng.state = seed_state
	_flash_age = 0.0
	_strength = lerpf(1.0, 0.4, distance)
	_nearness = clampf(1.0 - distance / LightningBolt.VISIBLE_DISTANCE, 0.0, 1.0)
	_strokes = [Vector3(0.0, rng.randf_range(0.18, 0.26), 1.0)]
	for i in range(rng.randi_range(1, 2) if LightningBolt.is_visible_at(distance) else rng.randi_range(0, 1)):
		_strokes.append(Vector3(_strokes[-1].x + rng.randf_range(0.10, 0.20), rng.randf_range(0.16, 0.26), rng.randf_range(0.45, 0.8)))
	bolt.build(rng, bearing, distance)
	light.basis = Basis.looking_at(-LightningBolt.direction(bearing, lerpf(0.35, 0.75, _nearness)))
	_travelling.append(Vector3(lerpf(SOUND_DELAY.x, SOUND_DELAY.y, distance), bearing, distance))


func _advance_sound(delta: float, shelter: float) -> void:
	# A roll already travelling from a strike still arrives as the rain lets up.
	for i in range(_travelling.size() - 1, -1, -1):
		_travelling[i].x -= delta
		if _travelling[i].x > 0.0: continue
		_roll(_travelling[i].y, _travelling[i].z)
		_travelling.remove_at(i)
	var outdoors := _listening_outdoors()
	var camera := get_viewport().get_camera_3d() if outdoors else null
	for roll in _rolls:
		var heard: Node = roll.spatial if outdoors else roll.flat
		var other: Node = roll.flat if outdoors else roll.spatial
		if other.playing:
			heard.stream = other.stream
			heard.pitch_scale = other.pitch_scale
			heard.play(other.get_playback_position())
			other.stop()
		if not heard.playing: continue
		heard.volume_db = roll.gain + SHELTER_DB * shelter
		if camera != null: roll.spatial.global_position = camera.global_position + LightningBolt.direction(roll.bearing, 0.3) * 20.0


func _roll(bearing: float, distance: float) -> void:
	var takes := FAR_TAKES
	if distance <= NEAR: takes = NEAR_TAKES
	elif distance <= LightningBolt.VISIBLE_DISTANCE: takes = MIDDLE_TAKES
	var trim := MIDDLE_TRIM_DB if takes == MIDDLE_TAKES else 0.0
	# The oldest roll gives way.
	var roll: Dictionary = _rolls.pop_front()
	_rolls.append(roll)
	roll.spatial.stop()
	roll.flat.stop()
	roll.bearing = bearing
	roll.gain = lerpf(LOUDNESS.x, LOUDNESS.y, distance) + trim
	var voice: Node = roll.spatial if _listening_outdoors() else roll.flat
	voice.stream = takes[rng.randi_range(0, takes.size() - 1)]
	voice.pitch_scale = rng.randf_range(0.9, 1.06)
	voice.volume_db = -80.0
	voice.play()


func _listening_outdoors() -> bool:
	var sfx := get_node_or_null("/root/Sfx")
	return sfx == null or sfx.listening_to(self)
