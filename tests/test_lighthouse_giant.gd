extends SceneTree
## Lighthouse giant: lock-on times, losing it, the stomp, relay coverage, dawn, the
## black apparition exclusion and the spawn rules. Spawning on real loaded ground is
## in test_streaming_generation.
const GIANT := preload("res://enemies/lighthouse_giant/lighthouse_giant.tscn")
const PLAYER := preload("res://player/player.tscn")
const VEHICLE := preload("res://rv/new_rv.tscn")
const LightExposure := preload("res://core/apparition_light_exposure.gd")
var failures: Array[String] = []
var world: Node3D
var clock: WorldClock
var giant: LighthouseGiant
var player: CharacterBody3D
var torch: OmniLight3D
var rules: LighthouseGiantSettings

func _init() -> void: run.call_deferred()

func check(ok: bool, note: String) -> void:
	if ok: return
	failures.append(note)
	push_error("FAIL: " + note)

func ticks(seconds: float) -> int: return ceili(seconds * Engine.physics_ticks_per_second)

## Runs physics until the condition holds and returns the seconds it took, or INF.
func until(condition: Callable, limit: float, each := Callable()) -> float:
	for tick in ticks(limit):
		if condition.call(): return float(tick) / Engine.physics_ticks_per_second
		if each.is_valid(): each.call()
		await physics_frame
	return INF

func run() -> void:
	world = Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	block(Vector3(900, 1, 900), Vector3(0, -0.5, 0))
	clock = WorldClock.new()
	clock.name = "WorldClock"
	clock.weather_running = false
	clock.running = false
	world.add_child(clock)
	clock.weather.set_weather(Vector3.ZERO, true)
	clock.set_time(1, 23.0)
	player = PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	torch = OmniLight3D.new()
	torch.visible = false
	player.add_child(torch)
	check_spawn_rules()
	check_difficulty()
	await check_lock()
	await check_investigation()
	await check_shake_off()
	await check_foot_stomp()
	await check_walk()
	await check_apparitions()
	await check_vehicle()
	await check_coverage()
	await check_dawn()
	world.free()
	if failures.is_empty(): print("PASS: LIGHTHOUSE_GIANT")
	else: print("FAILED: ", failures.size())
	quit(0 if failures.is_empty() else 1)

func block(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	world.add_child(body)
	return body

## A fresh giant at the origin looking down -Z.
func fresh(at := Vector3.ZERO) -> void:
	if is_instance_valid(giant): giant.free()
	giant = GIANT.instantiate()
	giant.position = at
	world.add_child(giant)
	rules = giant.settings
	await physics_frame

func aim(point: Vector3, aside := 0.0) -> void:
	var offset := point - giant.beam.global_position
	giant.aim_yaw = atan2(-offset.x, -offset.z) + deg_to_rad(aside)
	giant.aim_pitch = atan2(offset.y, offset.slide(Vector3.UP).length())

## Whether a light or sound draws the lamp in time. Until then it may be held pointing this far beside a place.
func noticed(seconds: float, beside := Vector3.INF, aside := 0.0) -> bool:
	var hold := func() -> void:
		if beside != Vector3.INF: aim(beside, aside)
	return await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.INVESTIGATE, seconds, hold) < INF

func chest() -> Vector3: return player.execution_contact_position()

## Easy and hard change its pace, never what a player can count on.
func check_difficulty() -> void:
	var levels: Array = Difficulty.Level.values().map(LighthouseGiantSettings.for_difficulty)
	var normal := LighthouseGiantSettings.new()
	for value: StringName in LighthouseGiantSettings.DIFFICULTY:
		check(value in normal, "The giant has a value called %s" % value)
		check(levels[1].get(value) == normal.get(value), "Normal keeps the plain %s" % value)
		var steps := [levels[1].get(value) - levels[0].get(value), levels[2].get(value) - levels[1].get(value)]
		check(steps[0] * steps[1] >= 0.0 and (steps[0] != 0.0 or steps[1] != 0.0), "%s changes one way from easy to hard" % value)
	for level: LighthouseGiantSettings in levels:
		check(level.foot_chase_speed > player.SPEED and level.foot_chase_speed < player.SPRINT_SPEED, "It is faster than a walk and slower than a sprint")
		check((level.stomp_foot_lock_seconds - 0.25) * player.SPEED > level.stomp_radius, "A walker who reacts in a quarter second can stop short of the foot")
		check(level.stomp_foot_lock_seconds < level.stomp_windup, "The foot is raised before its landing point is fixed")

func check_spawn_rules() -> void:
	check(SaveSceneCatalog.resolve(LighthouseGiantSpawns.SCENE, "monster") != null, "The checkpoint catalog knows the giant")
	var speaker_weather := func() -> bool: return clock.weather.sample().z >= WorldWeather.FOG_LIGHT
	check(LighthouseGiantSpawns.weather_allows(clock), "A clear night suits it")
	clock.set_time(1, 12.0)
	check(not LighthouseGiantSpawns.weather_allows(clock), "Daylight does not")
	clock.set_time(1, 23.0)
	for fog in [0.0, WorldWeather.FOG_LIGHT * 0.5, WorldWeather.FOG_LIGHT, WorldWeather.FOG_HEAVY]:
		clock.weather.set_weather(Vector3(0, 0, fog), true)
		check(LighthouseGiantSpawns.weather_allows(clock) != speaker_weather.call(), "Fog %.2f suits exactly one of the two giants" % fog)
	clock.weather.set_weather(Vector3.ZERO, true)
	var evening := LighthouseGiantSpawns.night_of(clock)
	clock.set_time(2, 3.0)
	check(LighthouseGiantSpawns.night_of(clock) == evening, "The hours after midnight belong to the same night")
	clock.set_time(1, 23.0)
	var field := WorldField.new(42)
	var cells := 0
	var rolled := 0
	var differs := false
	for x in range(-12, 13):
		for y in range(-12, 13):
			var cell := Vector2i(x, y)
			cells += 1
			var first := field.regions.rng(cell, "lighthouse_giant_night_1").randf() < LighthouseGiantSpawns.CHANCE
			rolled += int(first)
			differs = differs or first != (field.regions.rng(cell, "lighthouse_giant_night_2").randf() < LighthouseGiantSpawns.CHANCE)
	check(absf(float(rolled) / cells - LighthouseGiantSpawns.CHANCE) < 0.07, "Cells roll near the set chance: %d of %d" % [rolled, cells])
	check(differs, "Another night rolls other cells")
	var planned := {}
	for x in range(2, 12):
		planned = LighthouseGiantSpawns.plan(field, Vector2i(x, 3), 1)
		if not planned.candidates.is_empty(): break
	check(not planned.candidates.is_empty() and planned == LighthouseGiantSpawns.plan(WorldField.new(42), planned.segment, 1), "A seed, cell and night always give the same plan")
	for point: Vector3 in planned.candidates:
		check(LighthouseGiantSpawns.static_valid(field, point), "Candidates lie on open dry ground")
	check(not LighthouseGiantSpawns.static_valid(field, Vector3.ZERO), "The start area stays free")

func check_lock() -> void:
	player.position = Vector3(0, 0.05, -50)
	for lit: bool in [false, true]:
		torch.visible = lit
		await fresh()
		check(giant.shows_light(player) == lit, "A carried light gives the player away: %s" % lit)
		var wanted := rules.suspect_pause + (rules.suspect_lit_seconds + rules.lock_lit_seconds if lit else rules.suspect_dark_seconds + rules.lock_dark_seconds)
		var took := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.CHASE, wanted * 3.0 + 1.0, func() -> void: aim(chest()))
		check(absf(took - wanted) <= LighthouseGiant.SENSE_SECONDS + 0.15, "Lock-on with light %s takes %.2f s of %.2f" % [lit, took, wanted])
		check(giant.subject == player, "It hunts the player it saw")
	await fresh()
	var locked := await until(func() -> bool: return giant.lock > 0.0, 2.0, func() -> void: aim(chest(), rules.beam_half_angle_degrees + 6.0))
	check(locked == INF and giant.phase == LighthouseGiant.Phase.INVESTIGATE, "A light draws attention but never builds lock outside the beam")
	torch.visible = true
	await fresh()
	await until(func() -> bool: return giant.lock > 0.4, 3.0, func() -> void: aim(chest()))
	player.position = Vector3(0, 0.05, 80)
	var drained := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.PATROL, rules.suspect_seconds + 1.0)
	check(drained < INF, "Leaving the beam in time calls off the lock")
	torch.visible = false
	await check_suspicion()
	await check_patrol_light()
	await check_patrol_drift()

## Every pass of the beam counts, but it does not stick to people: a suspect is looked for
## where they were.
func check_suspicion() -> void:
	player.position = Vector3(0, 0.05, -50)
	await fresh()
	var stopped := func() -> bool: return giant.phase != LighthouseGiant.Phase.PATROL
	check(await until(stopped, 1.0, func() -> void: aim(chest(), rules.beam_half_angle_degrees * 1.1)) == INF, "A beam just beside an unlit player goes on")
	# The fastest patrol swing, both across the middle and well off it.
	var rate := rules.sweep_speed_degrees * rules.sweep_pace_range.y / Engine.physics_ticks_per_second
	for share: float in [0.0, 0.7]:
		await fresh()
		var aside := [-rules.beam_half_angle_degrees * 2.0]
		var sweep := func() -> void:
			aside[0] += rate
			aim(chest() + Vector3.UP * 50.0 * tan(deg_to_rad(rules.beam_half_angle_degrees * share)), aside[0])
		check(await until(stopped, rules.beam_half_angle_degrees * 4.0 / (rate * Engine.physics_ticks_per_second), sweep) < INF, "A full-speed swing %.0f%% off the player is noticed" % (share * 100.0))
	await fresh()
	check(await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.INSPECT, rules.suspect_dark_seconds + 0.3, func() -> void: aim(chest())) < INF, "A beam that rests on them stops")
	var seen := chest()
	player.position = player.position.rotated(Vector3.UP, deg_to_rad(40.0))
	var closest := INF
	for tick in ticks(rules.suspect_seconds * 0.8):
		await physics_frame
		closest = minf(closest, giant.beam_angle(chest()))
	check(giant.phase == LighthouseGiant.Phase.INSPECT and giant._held.distance_to(seen) < 1.0 and giant.lock == 0.0, "It combs the place where it saw them")
	check(closest > rules.beam_half_angle_degrees, "It does not follow someone who got away: %.1f degrees" % closest)
	check(await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.PATROL, rules.suspect_seconds) < INF, "Then it gives up")

## Patrol light wanders. Now and then it passes across someone in the open, but never stops on them.
func check_patrol_light() -> void:
	player.position = Vector3(0, 0.05, -rules.beam_range * 0.4)
	seed(1941)
	await fresh()
	giant.set_physics_process(false)
	check(rules.sweep_near_chance < 0.5, "Most swings go anywhere")
	check(rules.sweep_near_miss_degrees.x > rules.beam_half_angle_degrees, "A swing beside someone ends with them outside the light")
	var chance := rules.sweep_near_chance
	rules.sweep_near_chance = 1.0
	var bearing := giant._open_bearing().x
	var misses := func() -> Array:
		return range(200).map(func(_index: int) -> float:
			giant._next_swing()
			return absf(rad_to_deg(giant._sweep_goal - bearing)))
	var open: Array = misses.call()
	check(open.min() >= rules.sweep_near_miss_degrees.x - 0.01 and open.max() <= rules.sweep_near_miss_degrees.y + 0.01, "A favoured swing ends beside the player: %.1f to %.1f degrees" % [open.min(), open.max()])
	for side: float in [-30.0, 30.0]:
		giant.aim_yaw = giant.rotation.y + bearing + deg_to_rad(side)
		giant._next_swing()
		check((giant._sweep_goal - bearing) * side < 0.0, "It gets there by passing across them")
		check(absf(rad_to_deg(giant._sweep_pitch - giant._open_bearing().y)) <= rules.sweep_near_tilt_degrees + 0.01, "Its light reaches about as far as they are")
	giant.rotation.y += bearing + deg_to_rad(rules.sweep_degrees - 1.0)
	var edge := giant._open_bearing().x
	var inner: Array = range(200).map(func(_index: int) -> float:
		giant._next_swing()
		return absf(rad_to_deg(giant._sweep_goal - edge)))
	check(inner.min() >= rules.sweep_near_miss_degrees.x - 0.01, "Nor does it end on a player at the edge of the arc: %.1f degrees" % inner.min())
	giant.rotation.y = 0.0
	var wall := block(Vector3(20, 40, 1), Vector3(0, 20, -rules.beam_range * 0.2))
	await physics_frame
	check(misses.call().max() > rules.sweep_near_miss_degrees.y, "Nobody behind cover draws the light")
	wall.free()
	rules.sweep_near_chance = chance
	# No scripted aim, sound or light: only the wandering beam can find them.
	await fresh()
	var found := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.CHASE, 600.0)
	check(found < INF and giant.subject == player, "A wandering beam finds, holds and confirms an unlit player in time")

## A patrol shifts toward the survivor's area without ever closing in, then away again.
func check_patrol_drift() -> void:
	seed(1941)
	player.position = Vector3(0, 0.05, -500)
	await fresh()
	giant.set_physics_process(false)
	var gap := func() -> float: return (giant.home - player.global_position).slide(Vector3.UP).length()
	var limits := rules.patrol_drift_range
	check(limits.x < rules.beam_range and limits.y > rules.beam_range, "It comes within reach of its light and leaves it again")
	var closest := INF
	var legs_to_reach := 0
	var farthest_after := 0.0
	var longest := 0.0
	for leg in 200:
		var before := giant.home
		giant._drift_patrol()
		longest = maxf(longest, before.distance_to(giant.home))
		closest = minf(closest, gap.call())
		if closest > rules.beam_range: legs_to_reach += 1
		else: farthest_after = maxf(farthest_after, gap.call())
	check(longest <= rules.patrol_drift + 0.1, "One leg shifts the round by at most the set distance")
	check(legs_to_reach < 12, "The round reaches the survivor's area in %d legs" % legs_to_reach)
	check(closest >= limits.x - 0.1, "Its middle never closes in on them: %.0f m" % closest)
	check(farthest_after >= limits.y, "It wanders off again")
	check(farthest_after < limits.y + rules.patrol_drift, "And comes back")
	var kept := rules.patrol_drift
	rules.patrol_drift = 0.0
	var home := giant.home
	giant._drift_patrol()
	check(giant.home.is_equal_approx(home), "Without drift the round stays where it is")
	rules.patrol_drift = kept

func check_investigation() -> void:
	player.position = Vector3(rules.carried_light_range + 5.0, 0.05, 0)
	torch.visible = true
	var slowest := rules.notice_far_seconds + 0.5
	var within := rules.light_view_degrees * 0.5
	await fresh()
	check(not await noticed(slowest, chest(), within), "A distant flashlight is too faint")
	player.position = Vector3(20, 0.05, 0)
	await fresh()
	check(not await noticed(slowest, chest(), 180.0), "A light behind the lamp goes unseen, however close")
	check(not await noticed(slowest, chest(), rules.light_view_degrees + 5.0), "So does one just outside its view")
	check(not await noticed(rules.notice_near_seconds * 0.6, chest(), within), "It does not react at once")
	torch.visible = false
	check(not await noticed(1.0, chest(), within), "A brief flash is ignored")
	torch.visible = true
	var near := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.INVESTIGATE, slowest, func() -> void: aim(chest(), within))
	player.position.x = (rules.carried_light_range + rules.beam_range) * 0.5
	await fresh()
	var far := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.INVESTIGATE, slowest, func() -> void: aim(chest(), within))
	check(near < far and far < INF, "A close light registers sooner than a distant one: %.1f s and %.1f s" % [near, far])
	check(giant.last_seen.distance_to(chest()) <= player.position.x * deg_to_rad(rules.clue_error_degrees) + 1.0, "It gets a rough idea of the place")
	check(giant.subject == null, "An off-axis flashlight beyond beam reach draws the lamp")
	var approached := await until(func() -> bool: return giant.position.x > 1.0, 180.0 / rules.investigate_degrees + 2.0)
	check(approached < INF and giant.lock == 0.0, "It turns and approaches without locking from afar")
	var remembered := giant.last_seen
	torch.visible = false
	player.position.x *= -1.0
	for tick in ticks(0.5): await physics_frame
	check(giant.last_seen == remembered, "Switching off the light leaves only the old position")
	var resumed := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.PATROL, rules.search_seconds + 1.0)
	check(resumed < INF, "A cold trail ends in patrol")
	player.position = Vector3(rules.sprint_range * 0.7, 0.05, 0)
	var wall := block(Vector3(1, 24, 10), player.position * 0.5 + Vector3.UP * 12.0)
	torch.visible = true
	await fresh()
	check(not await noticed(slowest, chest(), within), "A wall hides a nearby light")
	torch.visible = false
	player.sprinting = true
	check(await noticed(slowest, chest(), 180.0), "Running behind cover can still be heard")
	for tick in ticks(90.0 / rules.investigate_degrees + rules.lock_dark_seconds): await physics_frame
	check(giant.lock == 0.0 and giant.subject == null, "Sound never confirms a target through a wall")
	player.sprinting = false
	player.position = player.position.normalized() * (rules.sprint_range + rules.hammer_range) * 0.5
	await fresh()
	check(not await noticed(slowest, chest(), 180.0), "Standing still out there is silent")
	player.hammering = true
	check(await noticed(slowest, chest(), 180.0), "Driving a ground anchor carries further than running")
	player.hammering = false
	wall.free()

func check_shake_off() -> void:
	# Out of sight behind a wall.
	player.position = Vector3(0, 0.05, -60)
	torch.visible = true
	await fresh()
	aim(chest())
	giant.lock_on(player)
	for tick in ticks(0.5): await physics_frame
	check(giant.phase == LighthouseGiant.Phase.CHASE and not giant._seen.is_empty(), "It keeps a lit player in sight while it chases")
	var wall := block(Vector3(12, 12, 1), Vector3(0, 6, -56))
	await physics_frame
	await physics_frame
	check(not giant.can_see(player, chest()), "A wall blocks its sight")
	var lost := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.SEARCH, rules.lose_lit_seconds + 1.0)
	check(absf(lost - rules.lose_lit_seconds) < 0.4, "Broken sight ends the chase after %.2f s" % lost)
	player.position = Vector3(0, 0.05, 200)
	var gave_up := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.PATROL, 26.0 + rules.search_seconds)
	check(gave_up < INF and giant.subject == null, "An empty search returns to patrol")
	wall.free()
	# Crossing the beam and turning the light off in full view is insufficient.
	player.position = Vector3(0, 0.05, -70)
	await fresh()
	aim(chest())
	giant.lock_on(player)
	for tick in ticks(0.3): await physics_frame
	player.position += Vector3(25, 0, 0)
	await physics_frame
	giant._sense()
	check(not giant._seen.is_empty(), "A light beside the beam is still noticed in a chase")
	torch.visible = false
	player.position += Vector3(25, 0, 0)
	giant._sense()
	check(not giant._seen.is_empty() and not giant._seen.beam, "It keeps sight of a dark runner outside the beam")
	var caught := await until(func() -> bool: return giant.beam_angle(chest()) <= rules.beam_half_angle_degrees, rules.lose_dark_seconds)
	check(caught < INF and giant.phase == LighthouseGiant.Phase.CHASE, "The lamp catches up without another lock")
	player.position.z = -rules.beam_range * 2.0
	giant._sense()
	var shaken := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.SEARCH, rules.lose_dark_seconds + 1.0)
	check(absf(shaken - rules.lose_dark_seconds) < 0.2, "Outrunning the beam ends pursuit after %.2f s" % shaken)

func check_foot_stomp() -> void:
	player.position = Vector3(0, 0.05, -2.8)
	await fresh()
	giant.lock_on(player)
	giant._sense()
	aim(chest())
	var began := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.STOMP, 3.0)
	check(began < INF and not player.is_player_dead, "In reach it raises its foot")
	await until(func() -> bool: return giant._landing_locked, rules.stomp_windup + 1.0)
	player.position.z -= rules.stomp_radius + 1.5
	await until(func() -> bool: return giant._struck, 2.0)
	check(giant._struck and not player.is_player_dead, "Stepping out from under the locked foot survives it")
	await fresh()
	player.position = Vector3(0, 0.05, -2.8)
	giant.lock_on(player)
	aim(chest())
	var died := await until(func() -> bool: return player.is_player_dead, 6.0)
	check(died < INF, "Standing under it is fatal")
	check(giant.visual.bone_world("foot.R").origin.slide(Vector3.UP).distance_to(giant._landing.slide(Vector3.UP)) < 0.6, "The foot comes down where the blow lands")
	giant.free()
	_replace_player()
	# Walking straight on does not outrun the foot. Stopping once it falls does.
	for reaction: float in [INF, rules.stomp_foot_lock_seconds * 0.45]:
		player.position = Vector3(0, 0.05, -12)
		await fresh()
		giant.lock_on(player)
		var falling := [0.0]
		var walk := func() -> void:
			if giant.phase == LighthouseGiant.Phase.STOMP and giant._landing_locked: falling[0] += 1.0 / Engine.physics_ticks_per_second
			player.velocity = Vector3.ZERO if falling[0] > reaction else Vector3.FORWARD * player.SPEED
			player.position += player.velocity / Engine.physics_ticks_per_second
		check(await until(func() -> bool: return giant._struck, 25.0, walk) < INF, "It catches up with a walker and stomps")
		check(player.is_player_dead == (reaction == INF), "A walker %s" % ("who never turns is hit" if reaction == INF else "who stops as the foot falls survives"))
		var miss: float = giant.visual.bone_world("foot.R").origin.slide(Vector3.UP).distance_to(giant._landing.slide(Vector3.UP))
		check(miss < 0.6, "A striding foot also comes down where the blow lands: %.2f m off" % miss)
		player.velocity = Vector3.ZERO
		giant.free()
		_replace_player()

func _replace_player() -> void:
	player.free()
	player = PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	torch = OmniLight3D.new()
	torch.visible = false
	player.add_child(torch)

## The planted foot stays on the ground, and no melody or far sound exists.
func check_walk() -> void:
	player.position = Vector3(0, 0.05, 300)
	await fresh()
	for tick in ticks(3.0): await physics_frame
	var lowest := INF
	var highest_low := -INF
	for tick in ticks(3.0):
		await physics_frame
		var low := minf(giant.visual.bone_world("foot.R").origin.y, giant.visual.bone_world("foot.L").origin.y) - giant.global_position.y
		lowest = minf(lowest, low)
		highest_low = maxf(highest_low, low)
	check(giant.velocity.length() > rules.patrol_speed * 0.7, "It patrols without a target")
	check(lowest > LighthouseGiant.ANKLE_HEIGHT - 0.12 and highest_low < LighthouseGiant.ANKLE_HEIGHT + 0.35, "One foot always carries it: %.2f to %.2f" % [lowest, highest_low])
	var speaker_reach: float = load("res://assets/audio/attenuation/giant.tres").max_distance
	for reach: SoundAttenuation in [LighthouseGiantAudio.HUM_FALLOFF, LighthouseGiantAudio.STEP.attenuation, LighthouseGiantAudio.PAD.attenuation]:
		check(reach.max_distance < speaker_reach, "Its own sounds carry less far than a Slender Speaker's")
	check(giant.find_children("*", "AudioStreamPlayer3D", true, false).all(func(voice: AudioStreamPlayer3D) -> bool: return voice.stream == LighthouseGiantAudio.HUM or voice.stream == null), "The hum is its only lasting sound")

func check_apparitions() -> void:
	await fresh()
	giant.set_physics_process(false)
	var spot := Vector3(0, 1.4, -30)
	aim(spot)
	giant._aim_lamp()
	var observer := Node3D.new()
	world.add_child(observer)
	observer.position = spot
	await physics_frame
	var point := PackedVector3Array([spot])
	var beam_lights: Array[Light3D] = [giant.beam.light, giant.beam.spill]
	check(giant.beam.light.light_energy > 0.0 and LightExposure.is_exposed(observer, point, beam_lights), "The beam does fall on the spot")
	var counted := LightExposure.active_lights(observer)
	check(beam_lights.all(func(light: Light3D) -> bool: return light not in counted), "The beam never counts as light that wakes a black apparition")
	giant.beam.light.remove_meta(LightExposure.IGNORED)
	check(giant.beam.light in LightExposure.active_lights(observer), "Only the explicit mark excludes it")
	observer.free()

func check_vehicle() -> void:
	var shell: Node3D = VEHICLE.instantiate()
	shell.position = Vector3(0, 1.7, -60)
	world.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	rv.current_power = rv.max_power
	rv.handbrake = true
	player.position = Vector3(40, 0.05, 60)
	for tick in ticks(1.5): await physics_frame
	rv.interior_requested = {"cabin": false, "service": false}
	rv.headlights_requested = false
	await fresh()
	for tick in 10: await physics_frame
	check(rv.lamps_powered and not giant.shows_light(rv), "Brake lights alone do not give an RV away")
	rv.headlights_requested = true
	for tick in 10: await physics_frame
	check(giant.shows_light(rv), "Headlights do")
	rv.headlights_requested = false
	rv.interior_requested.cabin = true
	for tick in 10: await physics_frame
	check(giant.shows_light(rv), "Cabin lights do")
	rv.interior_requested.cabin = false
	for tick in 10: await physics_frame
	aim(rv.global_position + Vector3.UP * 1.5)
	giant._sense()
	check(giant._seen.is_empty(), "An RV nobody is in is no target")
	# Last seen entering at the rear, then out of view in the driver's seat.
	player.global_position = rv.to_global(Vector3(0, 0, 6.5))
	giant.lock_on(player)
	aim(chest())
	giant._sense()
	player.set_physics_process(true)
	rv.get_node("DriverSeat").interact_hold(player)
	for tick in 10: await physics_frame
	check(LighthouseGiant.vehicle_around(player) == rv, "A driver counts as the RV")
	aim(rv.global_position + Vector3.UP * 1.5)
	giant._sense()
	check(giant._seen.get("target") == rv and not giant._seen.lit, "A dark, driven RV in the beam is seen")
	var slots := rv.get_node("StructureSlots") as RVStructureSlots
	var rear := slots.occupant("roof_2")
	check(giant._stomp_goal().distance_to(rear.global_position) < 1.0, "It remembers the rear entrance instead of tracking a hidden driver")
	var center := rv.global_position.slide(Vector3.UP)
	await fresh(center + Vector3.RIGHT * rules.engine_range * 0.75)
	check(rv.set_engine_running(true), "Engine starts for the sound check")
	var slowest := rules.notice_far_seconds + 0.5
	# Held well to the side, so the wandering beam cannot find it first.
	check(await noticed(slowest, rv.global_position, rules.light_view_degrees * 1.5) and not giant.shows_light(rv), "A dark running RV draws the lamp")
	rv.set_engine_running(false)
	rv.interior_requested.cabin = true
	for tick in 10: await physics_frame
	await fresh(center + Vector3.RIGHT * (rules.headlight_range + rules.cabin_light_range) * 0.5)
	var within := rules.light_view_degrees * 0.5
	check(not await noticed(slowest, rv.global_position, within), "Cabin light alone cannot reach that far")
	rv.headlights_requested = true
	for tick in 10: await physics_frame
	check(await noticed(slowest, rv.global_position, within) and giant.lock == 0.0, "Headlights attract it well beyond beam range")
	rv.headlights_requested = false
	# Start beside an occupied RV as in the playground. No scripted aim or lock.
	var distance: float = load("res://tests/playgrounds/lighthouse_giant_playground.gd").DISTANCES["Stomp on the RV"]
	await fresh(center + Vector3.RIGHT * distance)
	var roofs: Array[RVStructurePanel] = []
	for slot in RVStructureSlots.layout():
		if slot.kind == "roof" and slots.occupant(slot.id) != null: roofs.append(slots.occupant(slot.id))
	var before := roofs.map(func(panel: RVStructurePanel) -> float: return panel.current_health)
	var chasing := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.CHASE, 60.0)
	check(chasing < INF and giant.subject == rv, "The cabin light brings the beam down and starts a chase")
	var struck := await until(func() -> bool: return giant._struck, 20.0)
	check(struck < INF, "It walks up to a parked RV and stomps")
	var broken := 0
	var hurt := 0
	for index in roofs.size():
		var gone := not is_instance_valid(roofs[index]) or roofs[index].is_destroyed
		broken += int(gone)
		hurt += int(gone or roofs[index].current_health < before[index])
	check(hurt == 1 and (broken == 1) == (rules.stomp_panel_damage >= before.max()), "One stomp takes one roof panel: %d hurt, %d broken" % [hurt, broken])
	check(not player.is_player_dead, "The roof saves the driver from the first stomp")
	check(rv.global_position.y > 0.5 and rv.global_basis.y.y > 0.95, "The RV stays on its wheels")
	if broken == 1:
		check(slots.occupant("roof_0") == null, "Without a sighting it starts over the driver, not the nearest roof")
		await check_open_cabin(rv)
		check(slots.occupant("roof_1") != null and slots.occupant("roof_2") != null, "Other panels survive the direct attack")
	giant.free()
	_replace_player()
	shell.free()

func check_open_cabin(rv: Chassis) -> void:
	var seat := rv.get_node("DriverSeat")
	var raised := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.STOMP and not giant._landing_locked, 24.0)
	check(raised < INF, "It walks around to reach the exposed driver")
	if raised == INF: return
	await until(func() -> bool: return giant._landing_locked, rules.stomp_windup + 1.0)
	var landing := giant._landing
	check((landing - chest()).slide(Vector3.UP).length() < rules.stomp_radius, "The stomp aims at the seated driver")
	check(giant.beam_angle(chest()) <= rules.beam_half_angle_degrees, "The searchlight follows the driver")
	# Step into the aisle after the foot has committed.
	seat.exit_seat()
	player.global_position = rv.to_global(Vector3(0, 0.6, 0))
	player.velocity = Vector3.ZERO
	await until(func() -> bool: return giant._struck, rules.stomp_windup)
	check(giant._struck and not player.is_player_dead and giant._landing.slide(Vector3.UP).is_equal_approx(landing.slide(Vector3.UP)), "Moving after commitment dodges the cabin stomp")
	check(LighthouseGiant.vehicle_around(player) == rv, "The dodge stays inside the cabin")
	# Leave on the giant's side before the next swing is committed.
	var again := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.STOMP and not giant._landing_locked, 12.0)
	check(again < INF and not giant._seen.get("exposed", false), "It raises its foot over cover when the player disappears")
	player.rv_support.clear()
	var away := (giant.global_position - rv.global_position).slide(Vector3.UP).normalized()
	player.global_position = giant.global_position + away * (rules.stomp_reach + 1.0)
	player.global_position.y = 0.05
	var left := await until(func() -> bool: return giant.subject == player, rules.stomp_recovery + 1.0)
	check(left < INF and giant._hunting_speed() == rules.foot_chase_speed, "The chase leaves the empty vehicle and follows on foot")
	check(giant.phase != LighthouseGiant.Phase.STOMP, "Leaving before commitment cancels the stomp on the empty RV")
	var pursued := await until(func() -> bool: return giant.phase == LighthouseGiant.Phase.CHASE and giant.subject == player, rules.stagger_seconds + 0.5)
	check(pursued < INF, "After any vehicle contact it pursues the runner")
	# The missed stomp can destroy the seat. Stand in the same opening.
	giant.free()
	player.global_position = rv.to_global(Vector3(0, 0.6, -4))
	player.velocity = Vector3.ZERO
	await until(func() -> bool: return LighthouseGiant.vehicle_around(player) == rv, 1.0)
	check(LighthouseGiant.vehicle_around(player) == rv, "The survivor is back in the open cabin")
	await fresh(rv.global_position.slide(Vector3.UP) + Vector3.LEFT * 6.0)
	giant.lock_on(rv)
	var died := await until(func() -> bool: return player.is_player_dead, 12.0)
	check(died < INF, "A direct hit through the missing roof kills the occupant")

func check_coverage() -> void:
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	world.add_child(network)
	var radius: float = DispatchNetwork.rules().coverage_radius
	network.coverage.append(Vector2(0, -radius - 30.0))
	player.position = Vector3(0, 0.05, -45)
	torch.visible = true
	await fresh()
	aim(chest())
	giant.lock_on(player)
	var nearest := INF
	var watched := false
	for tick in ticks(rules.edge_watch_seconds + 12.0):
		await physics_frame
		nearest = minf(nearest, network.coverage_gap(giant.global_position))
		watched = watched or giant.phase == LighthouseGiant.Phase.WATCH
	check(nearest > 0.0, "It never steps into relay coverage: %.2f m" % nearest)
	check(watched and giant.phase == LighthouseGiant.Phase.LEAVE, "It watches from the edge, then walks away")
	player.position = Vector3(0, 0.05, -radius - 30.0)
	check(giant._nearest_survivor() == Vector3.INF, "Someone inside coverage does not draw its patrol")
	network.coverage.clear()
	check(giant._nearest_survivor() != Vector3.INF, "Anyone else does")
	world.remove_child(network)
	network.free()
	torch.visible = false

func check_dawn() -> void:
	player.position = Vector3(0, 0.05, 40)
	await fresh()
	player.camera.make_current()
	clock.set_time(2, 9.0)
	for tick in ticks(LighthouseGiant.LAMP_SECONDS + 0.5): await physics_frame
	check(is_instance_valid(giant) and giant.retiring and is_zero_approx(giant.lamp_power) and not giant.beam.visible, "Daylight puts the lamp out")
	giant._sense()
	check(giant._seen.is_empty(), "Without its lamp it sees nobody")
	var mate: CharacterBody3D = PLAYER.instantiate()
	mate.controls = RemoteControls.new()
	mate.position = Vector3(0, 0.05, 30)
	world.add_child(mate)
	mate.set_physics_process(false)
	player.position = Vector3(0, 0.05, 440)
	for tick in ticks(0.5): await physics_frame
	check(is_instance_valid(giant), "It stays while a teammate can still see it")
	var sfx := root.get_node("Sfx")
	check(not CombatTargeting.hunts_local(mate) and CombatTargeting.hunts_local(player), "Only the local player's chase is announced here")
	sfx._music.stop()
	sfx._chase_wait = 0.0
	giant.lock_on(mate)
	check(sfx._chase_wait == 0.0, "A teammate's chase has no sting on this screen")
	giant._go_away()
	mate.position = Vector3(0, 0.05, 440)
	for tick in ticks(0.5): await physics_frame
	mate.free()
	check(not is_instance_valid(giant), "It is gone once the haze hides it")
	clock.set_time(1, 23.0)
	await fresh()
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT), true)
	for tick in ticks(0.5): await physics_frame
	check(not is_instance_valid(giant) or giant.retiring, "Fog ends its night as well")
	clock.weather.set_weather(Vector3.ZERO, true)
