class_name WorldAirAudio
extends Node
## Quiet air that keeps a calm outdoors from being digitally silent: one loop
## each for open, wooded and dry ground, crossfaded by the listener's place.
## Night and fog thin it, and rain or a strong wind takes over from it. It plays
## on the Outdoors bus, so the RV cabin and a roof muffle it. Inside a walk-in
## building the tone named by its PoiDefinition fades in as the walls close in.

const BEDS: Dictionary[StringName, AudioStream] = {
	&"open": preload("res://assets/audio/ambience/air_open.ogg"),
	&"forest": preload("res://assets/audio/ambience/air_forest.ogg"),
	&"dry": preload("res://assets/audio/ambience/air_dry.ogg"),
}
## Level of the air at full weight and of a building tone, against their loops.
const AIR_DB := -20.0
const BUILDING_DB := -18.0
const NIGHT_DB := -3.0
const FOG_DB := -3.0
## The air wanders up to this far either way over tens of seconds, so it never sits still.
const DRIFT_DB := 2.5
const DRIFT_FREQUENCY := 0.04
const FADE_SECONDS := 2.0

var clock: WorldClock
## Where the forest weight and the building around the listener come from.
var ambience: WorldAmbience
## Playground controls: silence the air and the tones, gain on both, dry ground
## (negative reads the clock) and a tone heard under any roof.
var enabled := true
var gain_db := 0.0
var dry_override := -1.0
var building_override: AudioStream
## Linear level of each ground and of the building tone at the last update.
var levels: Dictionary[StringName, float] = {}
var building_level := 0.0
var _players: Dictionary[StringName, AudioStreamPlayer] = {}
var _building := AudioStreamPlayer.new()
var _drift := FastNoiseLite.new()
var _elapsed := 0.0
## Only picks loop starts and the drift; never touches gameplay randomness.
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_drift.seed = _rng.randi()
	_drift.frequency = DRIFT_FREQUENCY
	for ground in BEDS:
		var player := AudioStreamPlayer.new()
		player.name = "Air%s" % String(ground).capitalize()
		player.bus = &"Outdoors"
		player.stream = BEDS[ground]
		add_child(player)
		_players[ground] = player
		levels[ground] = 0.0
	_building.name = "BuildingTone"
	_building.bus = &"Ambience"
	add_child(_building)


func _exit_tree() -> void:
	for player: AudioStreamPlayer in _players.values(): player.stop()
	_building.stop()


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
	if not is_instance_valid(clock) or not is_instance_valid(ambience): return
	_elapsed += delta
	var sfx := get_node("/root/Sfx")
	var outdoors: bool = sfx.listening_outdoors() and enabled
	var weather := clock.effective_visual_weather()
	var share := 0.0
	if outdoors: share = presence(clock.daylight(), weather.z / WorldWeather.FOG_MEDIUM, weather.y / 2.0, clock.wind.strength())
	var weights := mix(ambience.forest, dry_override if dry_override >= 0.0 else clock.dry_haze)
	var step := delta / FADE_SECONDS
	var drift_db := DRIFT_DB * clampf(_drift.get_noise_1d(_elapsed) * 2.0, -1.0, 1.0)
	for ground in BEDS:
		levels[ground] = move_toward(levels[ground], weights[ground] * share, step)
		_play(_players[ground], levels[ground], AIR_DB + drift_db)
	_update_building(sfx, outdoors, step)


## Fades the current tone out before the tone of another building takes over.
func _update_building(sfx: Node, outdoors: bool, step: float) -> void:
	var tone: AudioStream = null
	var target := 0.0
	if outdoors and building_override != null:
		tone = building_override
		target = 1.0 if sfx.outdoor_shelter > 0.0 else 0.0
	elif outdoors and ambience.building != null:
		tone = ambience.building.building_tone
		target = ambience.enclosure
	if tone == null or (tone != _building.stream and building_level > 0.0): target = 0.0
	elif tone != _building.stream:
		_building.stop()
		_building.stream = tone
	building_level = move_toward(building_level, target, step)
	_play(_building, building_level, BUILDING_DB)


func _play(player: AudioStreamPlayer, level: float, level_db: float) -> void:
	if level < SoundLoop.SILENT_LEVEL:
		if player.playing: player.stop()
		return
	player.volume_db = level_db + gain_db + linear_to_db(level)
	if not player.playing: player.play(_rng.randf() * player.stream.get_length())
