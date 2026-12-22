class_name WorldAirAudio
extends Node
## Quiet air that keeps a calm outdoors from being digitally silent: one loop
## each for open, wooded and dry ground, crossfaded by the listener's place.
## Night and fog thin it, and rain or a strong wind takes over from it. It plays
## on the Outdoors bus, so the RV cabin and a roof muffle it. Under a building's
## roof a room tone for its material fades in. Without streams it is silent.

const GROUNDS: Array[StringName] = [&"open", &"forest", &"dry"]
## Level of the air at full weight and of a room tone, against their loops.
const AIR_DB := -20.0
const ROOM_DB := -18.0
const NIGHT_DB := -3.0
const FOG_DB := -3.0
## The air wanders this far either way over tens of seconds, so it never sits still.
const DRIFT_DB := 2.5
const DRIFT_FREQUENCY := 0.04
const FADE_SECONDS := 2.0

var clock: WorldClock
## Where the forest and deadwood weights come from.
var ambience: WorldAmbience
## Ground to loop; a missing ground is silent.
var beds: Dictionary[StringName, AudioStream] = {}
## Room tone heard under a building's roof; null leaves it silent.
var room: AudioStream
## Playground controls: gain on both layers, and dry ground, negative reads the clock.
var gain_db := 0.0
var dry_override := -1.0
## Linear level of each ground and of the room at the last update.
var levels: Dictionary[StringName, float] = {}
var room_level := 0.0
var _players: Dictionary[StringName, AudioStreamPlayer] = {}
var _room := AudioStreamPlayer.new()
var _drift := FastNoiseLite.new()
var _elapsed := 0.0
## Only picks loop starts and the drift; never touches gameplay randomness.
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_drift.seed = _rng.randi()
	_drift.frequency = DRIFT_FREQUENCY
	for ground in GROUNDS:
		var player := AudioStreamPlayer.new()
		player.name = "Air%s" % String(ground).capitalize()
		player.bus = &"Outdoors"
		add_child(player)
		_players[ground] = player
		levels[ground] = 0.0
	_room.name = "BuildingTone"
	_room.bus = &"Ambience"
	add_child(_room)


func _exit_tree() -> void:
	for player: AudioStreamPlayer in _players.values(): player.stop()
	_room.stop()


## Equal-power weight of each ground for forest and dry amounts of 0 to 1.
static func mix(forest: float, dry: float) -> Dictionary[StringName, float]:
	var arid := clampf(dry, 0.0, 1.0)
	var wooded := clampf(forest, 0.0, 1.0) * (1.0 - arid)
	return {&"open": sqrt(maxf(0.0, 1.0 - arid - wooded)), &"forest": sqrt(wooded), &"dry": sqrt(arid)}


## Linear level left by daylight, fog and rain of 0 to 1 and a wind strength of 0 to 3.
static func presence(daylight: float, fog: float, rain: float, strength: float) -> float:
	var thinned := db_to_linear(NIGHT_DB * (1.0 - daylight) + FOG_DB * clampf(fog, 0.0, 1.0))
	return thinned * (1.0 - clampf(rain, 0.0, 1.0)) \
		* (1.0 - smoothstep(float(WorldWind.BREEZE), float(WorldWind.STRONG), strength))


func _process(delta: float) -> void:
	if not is_instance_valid(clock): return
	_elapsed += delta
	var sfx := get_node("/root/Sfx")
	var outdoors: bool = sfx.listening_outdoors()
	var weather := clock.effective_visual_weather()
	var share := 0.0
	if outdoors: share = presence(clock.daylight(), weather.z / WorldWeather.FOG_MEDIUM, weather.y / 2.0, clock.wind.strength())
	var wooded := ambience.forest if is_instance_valid(ambience) else 0.0
	var weights := mix(wooded, dry_override if dry_override >= 0.0 else clock.dry_haze)
	var step := delta / FADE_SECONDS
	for ground in GROUNDS:
		levels[ground] = move_toward(levels[ground], weights[ground] * share, step)
		_play(_players[ground], beds.get(ground), levels[ground], AIR_DB + DRIFT_DB * _drift.get_noise_1d(_elapsed) * 2.0)
	room_level = move_toward(room_level, 1.0 if outdoors and _under_building_roof(sfx) else 0.0, step)
	_play(_room, room, room_level, ROOM_DB)


func _play(player: AudioStreamPlayer, stream: AudioStream, level: float, level_db: float) -> void:
	if player.stream != stream:
		player.stop()
		player.stream = stream
	if stream == null or level < SoundLoop.SILENT_LEVEL:
		if player.playing: player.stop()
		return
	player.volume_db = level_db + gain_db + linear_to_db(level)
	if not player.playing: player.play(_rng.randf() * stream.get_length())


## The RV has a roof too, but its cabin is not a building.
func _under_building_roof(sfx: Node) -> bool:
	var camera: Camera3D = sfx.listener_camera()
	return camera != null and sfx.outdoor_shelter > 0.0 and sfx.bus_at(camera.global_position, camera.get_world_3d()) != &"Cabin"
