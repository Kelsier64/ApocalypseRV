extends SceneTree
## The bunker room that leaks like rain: seeded choice, covered footsteps, covered monsters.

const WAIT := preload("res://tests/support/test_wait.gd")
const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const ALARMS := preload("res://world/instances/bunker_alarm_placement.gd")
const OVERPRINT := preload("res://enemies/overprint/overprint.tscn")
const SWEPT_SEEDS: Array[int] = [3, 8, 12, 20]
var failed := false
var stage: Node3D
var inside: PoiInterior
var player: CharacterBody3D
var rain: BunkerDownpour
var sfx: Node
var heard: Array[float] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	sfx = root.get_node("Sfx")
	await _placement()
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Rain room")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	if await WAIT.until(self, func(): return stage.inspection_light != null, 60000):
		inside = stage.inside
		player = stage.player
		rain = inside.noise.downpour
		_check(rain != null, "The playground seed has a rain room")
		if rain != null:
			await _footsteps()
			await _listening()
	else: _check(false, "Rain playground built")
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.free()
	_check(sfx.monster_masking == 0.0, "Leaving the bunker uncovers monsters again")
	await process_frame
	if not failed: print("PASS: bunker rain room placement, covered footsteps and covered monsters")
	quit(int(failed))


func _placement() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var with := 0
	var without := 0
	for seed_value in SWEPT_SEEDS:
		var bunker := PoiInterior.new()
		bunker.populate_content = false
		viewport.add_child(bunker)
		if not await bunker.build(seed_value):
			_check(false, "Bunker %d builds" % seed_value)
			bunker.free()
			continue
		var water := bunker.noise.downpour
		if water == null: without += 1
		else:
			with += 1
			_check_room(bunker, water)
		var signature := _signature(bunker)
		var saved := bunker.snapshot()
		bunker.free()
		var again := PoiInterior.new()
		again.populate_content = false
		viewport.add_child(again)
		_check(await again.build(1, saved) and _signature(again) == signature, "Seed %d repeats its rain on return" % seed_value)
		again.free()
	_check(with > 0 and without > 0, "Some bunkers have a rain room and some do not")
	viewport.free()


func _signature(bunker: PoiInterior) -> Array:
	var water := bunker.noise.downpour
	return [] if water == null else [water.flood.room_index, water.streams]


func _check_room(bunker: PoiInterior, water: BunkerDownpour) -> void:
	var room := water.flood.room
	_check(not water.flood.pit.has_area(), "No deep water hides under the rain")
	_check(not ALARMS.is_corridor(bunker, water.flood.room_index), "The rain falls in a room, not in a corridor")
	var over_water := 0
	for fall in water.streams:
		var top := fall.y + fall.w
		if absf(fall.x) > room.footprint.x * 0.5 or absf(fall.z) > room.footprint.y * 0.5 \
				or top > room.clear_height + 0.06 or fall.w <= 0.0 or fall.y < BunkerFlood.SETTINGS.flood_depth:
			_check(false, "Every drop falls from the ceiling to something in the room (%s)" % fall)
			return
		if is_equal_approx(fall.y, BunkerFlood.SETTINGS.flood_depth): over_water += 1
	_check(over_water > room.footprint.x * room.footprint.y, "Water falls all over the floor")
	_check(over_water < water.streams.size(), "Drops also burst on the furniture")


func _step_at(at: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position += at + Vector3.UP * 0.02 - player.feet_position()
	player.force_update_transform()
	_check(player.get_node("Footsteps").step(), "The boot finds the floor")


func _footsteps() -> void:
	stage.rain_stage.visit_room()
	await physics_frame
	player.set_physics_process(false)
	var door: Transform3D = stage.rain_stage.doorway()
	var room := rain.flood.room
	var out := (door.origin - room.global_position).slide(Vector3.UP)
	var axis := door.basis.z.normalized() * signf(door.basis.z.dot(out))
	var floor_y := room.global_position.y
	var in_rain := Vector3(door.origin.x, floor_y, door.origin.z) - axis
	var dry := in_rain + axis * 2.0
	var rules := inside.noise.rules
	_check(rain.covers(in_rain) and not rain.covers(dry), "The water covers its own room only")
	inside.noise.heard.connect(func(_at: Vector3, loudness: float): heard.append(loudness))
	inside.noise.stepped.connect(func(_at: Vector3, loudness: float): heard.append(loudness))
	_check(stage.rain_stage.spawn_raker(true), "A Raker fits near the room")
	var raker: Raker = stage.rain_stage.raker
	raker.set_physics_process(false)
	raker.global_position = dry + axis * rules.running_loudness * 0.3
	var mass: Overprint = OVERPRINT.instantiate()
	inside.entities.add_child(mass)
	mass.global_position = raker.global_position
	mass.configure(inside, player)
	mass.set_physics_process(false)
	mass.settings = mass.settings.duplicate()
	mass.settings.sleeping_hearing = 2.0
	player.sprinting = true
	_step_at(in_rain)
	player.sprinting = false
	_step_at(in_rain)
	_check(heard.is_empty(), "Nothing hears running or walking in the rain room")
	_check(raker.bunker_behavior.dormant and mass.phase == Overprint.Phase.ASLEEP, "The Raker and the Overprint sleep on")
	player.sprinting = true
	_step_at(dry)
	_check(heard == [rules.running_loudness], "Running outside the room is heard")
	_check(not raker.bunker_behavior.dormant and mass.phase != Overprint.Phase.ASLEEP, "and wakes them both")
	player.sprinting = false
	raker.bunker_behavior.dormant = true
	inside.noise.emit_noise(in_rain, rules.gunshot_loudness)
	_check(not raker.bunker_behavior.dormant, "A gunshot in the rain room still carries")
	mass.free()


func _listening() -> void:
	var raker: Raker = stage.rain_stage.raker
	var water := rain.get_node("Water") as SoundLoop
	stage.rain_stage.visit_door()
	player.set_physics_process(false)
	_check(await WAIT.until(self, func(): return sfx.monster_masking == 0.0 and water.playing, 5000), "The water is heard through the doorway")
	var outside := water.volume_db
	raker.global_position = player.global_position + Vector3(0, 0, 6)
	var clear := _raker_level(raker)
	stage.rain_stage.visit_room()
	player.set_physics_process(false)
	_check(await WAIT.until(self, func(): return sfx.monster_masking == 1.0, 5000), "Inside, the water covers monsters")
	_check(water.volume_db > outside, "It is louder inside")
	raker.global_position = player.global_position + Vector3(0, 0, 6)
	_check(_raker_level(raker) < clear - 20.0, "A Raker coming closer is not heard over the water")
	_check(not sfx.accent(&"chase", raker), "and no accent gives it away")
	raker.global_position = player.camera.global_position + Vector3(0, -1.0, 0.5)
	_check(is_equal_approx(_raker_level(raker), clear), "One within reach is")
	_check(sfx.monster_mask_db(player) == 0.0, "The player's own sounds stay as they are")


## Level at which one of its footsteps starts to play.
func _raker_level(raker: Raker) -> float:
	sfx.stop_all()
	raker.force_update_transform()
	_check(sfx.play(preload("res://assets/audio/events/raker/step.tres"), raker), "The footstep plays")
	for voice: AudioStreamPlayer3D in sfx._voices:
		if voice.playing and sfx._sources.get(voice) == raker: return voice.volume_db
	return -INF


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + detail)
