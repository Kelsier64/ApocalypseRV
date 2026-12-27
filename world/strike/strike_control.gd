class_name StrikeControl
extends Node
## The strike on an overdue quota: the alarm on the body's own link, the rounds it warns of, and the
## final round that ends the run. DispatchNetwork owns one and keeps the countdown; this node owns
## everything heard, seen and harmed. Times here are real seconds.

enum Stage { OFF, SIREN, INCOMING, REPRINT }
const SIREN := preload("res://assets/audio/strike/siren.wav")
const INCOMING := preload("res://assets/audio/strike/incoming.wav")
const THUD := preload("res://assets/audio/strike/thud.wav")
const NEAR := preload("res://assets/audio/attenuation/strike.tres")
const CLOUD := preload("res://enemies/barrel_explosion_effect.gd")
const STEADY_DB := -22.0 ## The even pairs never change level: the alarm is in the body, so louder only means closer.
const LOUD_DB := -17.0 ## At the top pace.
const PAIR := 0.32 ## Closest interval for a whole pair. Tighter ones shorten both notes and the gap.
const NOTES: Array[Vector2] = [Vector2(0.0, 0.095), Vector2(0.148, 0.127)] ## Start and length of each note in siren.wav.
const FADE := 0.012 ## Release of a shortened note.
const PEAK_PAIRS := 4 ## Whole pairs at the top pace before the alarm ends outdoors.
const CABIN_BOOST_DB := 14.0 ## The shell muffles the whistle, yet a driver has to hear it start over the engine.
const LAST_CALL := 2.0 ## Seconds before a hit that the alarm is loudest, and the whole warning of the second final hit.
const RESUME := 1.4 ## Silence after a hit.
const OUTDOORS := 2.5 ## Seconds in the open before the final round is sent.
const COVER := 1.5 ## Metres above the head that count as a roof.
const LOW := 0.9 ## Anything lower is ground, such as a paved yard.
const HULL := Chassis.CABIN
const AHEAD_SPREAD := 6.0 ## Metres to either side of the course for a round in front, so it stays in the windscreen.
const REAR := Vector2(2.5, 4.5) ## A hit on a vehicle comes through the roof this far behind its middle, away from the driver.
const DUD_SHAKE := 0.35 ## Share of the shaking a dud gives.
const RATTLE := preload("res://assets/audio/events/rv/panel_rattle.tres")
const KEEP := 420.0 ## Craters farther from the player are forgotten.
const PlayerVisual := preload("res://player/player_model_visual.gd")
const OUTSIDE := Vector2(13.0, 3.2) ## Distance and height of the view of the vehicle's end.
const OUTSIDE_LEAD := 0.9 ## Seconds before the hit that the view leaves the body.
const SHOWN := 3.0 ## Seconds the vehicle burns before everything is cut. The body has landed by then.
const THROW_UP := 8.0 ## m/s upwards of a body blown out of the vehicle.
const THROW_LANDS := Vector2(3.2, 5.5) ## Where it comes down: metres beside the line to the view outside, and short of the view.
const THROW_SPIN := 5.0 ## rad/s
const AWAKE := 0.6 ## Default of `awake`.
const DENIED_AFTER := 3.0 ## Seconds without a working print before the run is closed.
const PATIENCE := 45.0
const CAUSE := "strike"

var network: DispatchNetwork
var stage := Stage.OFF
var final := false ## The round on its way is the final one.
var flight := 0.0 ## Seconds until the round on its way hits.
var target := Vector2.ZERO
var rounds: Array[StrikeImpact] = []
var ending: RunEnding
var awake := AWAKE ## Seconds of control in the new body before the last alarm.
var rng := RandomNumberGenerator.new()
var _next := 0.0 ## Seconds until the next hit.
var _grace := 0.0
var _open := 0.0
var _beat := 0.0
var _approach: AudioStreamWAV ## The acceleration, then the top pace, long enough to reach the hit.
var _cut: AudioStreamWAV ## The same, ending by itself after PEAK_PAIRS.
var _whistle := 0.0 ## Seconds before the hit that the whistle starts, fixed for each round to stay on the beat.
var _run_up := 0.0 ## Seconds of acceleration at the start of _approach.
var _waited := 0.0
var _toned := false
var _dud := false
var _following := false ## The round on its way keeps its place beside the vehicle.
var _carrier: Chassis
var _beside := Vector2.ZERO ## That place on the vehicle's own ground plan: x to the right, y to the rear.
var _round: StrikeImpact
var _second: StrikeImpact ## The round that ends the run.
var _burst := false
var _home: Chassis ## The vehicle that printed the last body.
var _outside: Camera3D
var _siren := AudioStreamPlayer.new()
var _thud := AudioStreamPlayer.new()
var _incoming := AudioStreamPlayer3D.new()


func _init() -> void:
	name = "StrikeControl"
	rng.randomize()


func _ready() -> void:
	_siren.bus = &"Self"
	_thud.bus = &"Effects"
	_thud.stream = THUD
	_incoming.stream = INCOMING
	NEAR.apply(_incoming)
	for player: Node in [_siren, _thud, _incoming]: add_child(player)


func _process(delta: float) -> void:
	for item in rounds: item.advance(delta)
	var quota := network.dispatch.quota if network.dispatch != null else null
	var player := _player()
	if quota == null or not quota.under_strike() or player == null:
		if stage != Stage.OFF: stand_down()
		return
	if is_instance_valid(ending): return
	var dead: bool = player.is_player_dead
	_grace = DispatchNetwork.rules().reprint_grace if dead else maxf(0.0, _grace - delta)
	if stage == Stage.OFF:
		stage = Stage.SIREN
		_next = DispatchNetwork.rules().first_round
		_beat = 0.0
		_approach = null
	match stage:
		Stage.SIREN: _sound_siren(delta, quota, player, dead)
		Stage.INCOMING: _fly(delta, quota, player)
		Stage.REPRINT: _watch_reprint(delta, player)


## A delivery or a corrected record calls everything off, also the round in the air.
func stand_down() -> void:
	stage = Stage.OFF
	final = false
	_siren.stop()
	_incoming.stop()
	if is_instance_valid(_round):
		rounds.erase(_round)
		_round.queue_free()
	_round = null
	_following = false


## 0 at the authorization, 1 at the final strike.
func progress() -> float:
	return clampf(1.0 - network.strike_seconds() / maxf(network.strike_length(), 0.001), 0.0, 1.0)


func _along(pair: Vector2) -> float:
	return lerpf(pair.x, pair.y, progress())


func _sound_siren(delta: float, quota: DispatchQuota, player: CharacterBody3D, dead: bool) -> void:
	var rules := DispatchNetwork.rules()
	if quota.phase == DispatchQuota.Phase.FINAL:
		if dead:
			_close_unit(player)
			return
		_open = _open + delta if exposed(player) else 0.0
		_alarm(delta, rules.final_lead + OUTDOORS - _open if _open > 0.0 else INF, indoors(player) == null)
		if _open >= OUTDOORS: launch(player, true)
		return
	_next -= delta
	var lead := _along(rules.strike_lead)
	if dead: _siren.stop()
	# No acceleration towards a round the final strike would replace.
	else: _alarm(delta, _next if network.strike_seconds() > _next else INF, indoors(player) == null)
	if dead or _grace > 0.0: _next = maxf(_next, _grace + lead) # Lock after the grace, yet accelerate towards it in full.
	elif _next <= lead and network.strike_seconds() > lead: launch(player, false)


## Even pairs, then one clip that accelerates to the top pace. Outdoors it ends on a whole pair, rests a
## few beats and leaves the whistle alone, so its direction is clear. Indoors silence would sound like a
## delivery, so the alarm runs on.
func _alarm(delta: float, left: float, outdoors := false) -> void:
	_beat -= delta
	var rules := DispatchNetwork.rules()
	var base := _along(rules.strike_beat)
	if _approach == null: _compose(base)
	var until_run := left - warning()
	if until_run <= 0.0:
		_siren.volume_db = lerpf(STEADY_DB, LOUD_DB, minf(-until_run / _run_up, 1.0)) + 5.0 * clampf(LAST_CALL + 1.0 - left, 0.0, 1.0)
		var clip := _cut if outdoors else _approach
		if -until_run >= clip.get_length():
			# The clip ends by itself on its last whole pair, unless playback has fallen behind.
			if _siren.stream != clip or left <= _whistle: _siren.stop()
			return
		if _siren.stream != clip or not _siren.playing:
			_siren.stream = clip
			_siren.play(-until_run)
		return
	# Spread the even pairs so the last one leads straight into the acceleration.
	if _beat > 0.0 or until_run < base * 0.5: return
	_beat = base if is_inf(until_run) else until_run / roundi(until_run / base)
	_siren.stream = SIREN
	_siren.volume_db = STEADY_DB
	_siren.play()


## Seconds from the first accelerating pair to the hit.
func warning() -> float:
	var rules := DispatchNetwork.rules()
	if _approach == null: _compose(_along(rules.strike_beat))
	return _whistle + (PEAK_PAIRS + rules.strike_rest) * rules.strike_top_gap + _run_up


## Joined to the sample, because frame timing would shake pairs this close together.
func _compose(base: float) -> void:
	var rules := DispatchNetwork.rules()
	var top := rules.strike_top_gap
	var data := PackedByteArray()
	_run_up = 0.0
	# Back from the top pace, each second slows the pairs by the same ratio.
	while true:
		var gap := top * pow(base / top, _run_up / rules.strike_ramp)
		if _run_up + gap > rules.strike_ramp: break
		data = _pair(gap) + data
		_run_up += gap
	var held := _pair(top)
	for i in PEAK_PAIRS: data.append_array(held)
	_whistle = _along(rules.strike_whistle)
	_cut = _clip(data)
	for i in ceili(_whistle / top) + rules.strike_rest + 1: data.append_array(held)
	_approach = _clip(data)


func _clip(data: PackedByteArray) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = SIREN.mix_rate
	clip.data = data
	return clip


## One pair of PCM16 samples filling `seconds`, at its original pitch.
func _pair(seconds: float) -> PackedByteArray:
	var rate := SIREN.mix_rate
	var fade := int(FADE * rate)
	var shorten := minf(seconds / PAIR, 1.0)
	var data := PackedByteArray()
	for note in NOTES:
		data.append_array(_silence(roundi(note.x * shorten * rate) * 2 - data.size()))
		var from := roundi(note.x * rate)
		var length := int(note.y * shorten * rate)
		var piece := SIREN.data.slice(from * 2, (from + length) * 2)
		for i in fade:
			var at := (length - 1 - i) * 2
			piece.encode_s16(at, piece.decode_s16(at) * i / fade)
		data.append_array(piece)
	data.append_array(_silence(roundi(seconds * rate) * 2 - data.size()))
	return data


func _silence(bytes: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(bytes)
	data.fill(0)
	return data


## Lock the target without interrupting the body's countdown.
func launch(player: CharacterBody3D, last: bool) -> void:
	var rules := DispatchNetwork.rules()
	stage = Stage.INCOMING
	final = last
	_open = 0.0
	if _approach == null: _compose(_along(rules.strike_beat))
	flight = rules.final_lead if last else _along(rules.strike_lead)
	var origin := position_of(player)
	if last:
		target = Vector2(origin.x, origin.z)
		return
	_dud = rng.randf() < rules.dud_share
	_carrier = _vehicle(player)
	_following = _carrier != null
	if _following:
		_beside = beside()
		target = _place(_beside, 0.0)
		return
	target = aim(origin, _travel(player), flight, _along(rules.strike_error))
	_round = _prepare(target, _dud, flight)


## A place around a vehicle, mostly in front, where the blast just misses the whole hull.
func beside() -> Vector2:
	var rules := DispatchNetwork.rules()
	var half := Vector2(HULL.size.x, HULL.size.z) * 0.5
	var clear := rules.blast_radius + rng.randf_range(rules.drive_clearance.x, rules.drive_clearance.y)
	if rng.randf() < rules.drive_front_share: return Vector2(rng.randf_range(-AHEAD_SPREAD, AHEAD_SPREAD), -half.y - clear)
	match rng.randi() % 3:
		0: return Vector2(-half.x - clear, rng.randf_range(-half.y, 0.0))
		1: return Vector2(half.x + clear, rng.randf_range(-half.y, 0.0))
	return Vector2(rng.randf_range(-half.x, half.x), half.y + clear)


## Chance that a round meant for a vehicle at this speed hits it.
func hit_chance(speed: float) -> float:
	var rules := DispatchNetwork.rules()
	return lerpf(rules.drive_hit_chance.x, rules.drive_hit_chance.y, clampf(speed / rules.drive_hit_speed, 0.0, 1.0))


## A place on the vehicle's ground plan, where it will be in `lead` seconds.
func _place(local: Vector2, lead: float) -> Vector2:
	var back := _carrier.global_basis.z.slide(Vector3.UP)
	back = back.normalized() if back.length() > 0.1 else Vector3.BACK
	var at := _carrier.global_position + _carrier.linear_velocity * lead + Vector3.UP.cross(back) * local.x + back * local.y
	return Vector2(at.x, at.z)


## The last moment, or the player got out: only now is it settled whether the vehicle is hit.
func _commit() -> void:
	_following = false
	if is_instance_valid(_carrier):
		var speed := _carrier.linear_velocity.slide(Vector3.UP).length()
		if rng.randf() < hit_chance(speed):
			_beside = Vector2(0.0, rng.randf_range(REAR.x, REAR.y))
			_dud = false
		elif _beside.y < -HULL.size.z * 0.5 and speed > 1.0:
			_dud = false # Nobody could stop before a dud this close in front.
		target = _place(_beside, clampf(flight, 0.0, StrikeImpact.SEEN))
	_round = _prepare(target, _dud, maxf(flight, 0.0))


## Where a round is laid for a player on foot: ahead of them, off by up to `error`.
func aim(origin: Vector3, velocity: Vector3, lead: float, error: float) -> Vector2:
	var ahead := origin + velocity * lead
	return Vector2(ahead.x, ahead.z) + Vector2.from_angle(rng.randf() * TAU) * error * sqrt(rng.randf())


func _fly(delta: float, quota: DispatchQuota, player: CharacterBody3D) -> void:
	flight -= delta
	if final:
		var here := position_of(player)
		target = Vector2(here.x, here.z)
	elif _following:
		if _vehicle(player) != _carrier or flight <= StrikeImpact.SEEN: _commit()
		else: target = _place(_beside, 0.0)
	if player.is_player_dead: _siren.stop()
	elif flight > 0.0: _alarm(delta, flight, indoors(player) == null)
	_sound_incoming(player)
	if final and _round == null and flight <= StrikeImpact.SEEN: _round = _prepare(target, false, maxf(flight, 0.0))
	if flight <= 0.0: _land(quota, player)


func _sound_incoming(player: CharacterBody3D) -> void:
	if flight > _whistle or flight <= 0.0: return
	if indoors(player) != null:
		_incoming.stop()
		return
	var height: float = _ground(target.x, target.y)[0]
	_incoming.global_position = Vector3(target.x, height + 2.0 + 14.0 * flight, target.y)
	var sfx := get_node("/root/Sfx")
	_incoming.bus = sfx.bus_at(_incoming.global_position, player.get_world_3d())
	_incoming.volume_db = CABIN_BOOST_DB if sfx.bus_at(position_of(player), player.get_world_3d()) == &"Cabin" else 0.0
	if not _incoming.playing: _incoming.play(maxf(0.0, INCOMING.get_length() - flight))


func _land(quota: DispatchQuota, player: CharacterBody3D) -> void:
	_siren.stop()
	_incoming.stop()
	stage = Stage.SIREN
	_beat = RESUME
	_approach = null
	_next = _along(DispatchNetwork.rules().strike_interval)
	var item := _round
	_round = null
	var middle: Vector3 = Vector3(target.x, _ground(target.x, target.y)[0], target.y) if final else item.crater.global_position
	var above := _in_the_way(middle)
	var rv: Node3D = above.get("rv")
	if item.dud and (not above.is_empty() or _crowded(middle, player)):
		# A dud is a solid obstacle, so it never stands inside something.
		rounds.erase(item)
		item.queue_free()
		item = _prepare(target, false, 0.0)
	var origin := middle + Vector3.UP * 0.6
	if not above.is_empty():
		item.strike_above(above.point)
		origin = above.point + Vector3.UP * 0.3 # Outside, so whatever it met shields the people under it.
	item.advance(0.001)
	if not item.dud: _harm(item, origin, rv)
	_feel(origin, item.dud, player)
	_shake(origin, item.dud, player)
	if not final: return
	final = false
	if not exposed(player) and not player.is_player_dead: return # They reached cover; the next one waits for them.
	_close_unit(player)


## The network has written the unit off. The fabricator still prints, because the network cannot stop it.
func _close_unit(player: CharacterBody3D) -> void:
	player.recovery.condemned = true
	network.dispatch.quota.lose()
	player.blame(CAUSE)
	player.kill()
	# A protected operator needs no reprint to identify the vehicle for the last round.
	if not player.is_player_dead:
		_home = _vehicle(player)
		if _home == null:
			var nearest := INF
			for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
				if not rv is Chassis or not WorldEntities.same_world(player, rv): continue
				var distance := player.global_position.distance_squared_to(rv.global_position)
				if distance < nearest:
					nearest = distance
					_home = rv
	_siren.stop()
	stage = Stage.REPRINT
	_waited = 0.0
	_open = 0.0
	_toned = false
	_second = null
	_burst = false


## The reprint runs its whole course: the player wakes, has control for a moment, and is hit again.
func _watch_reprint(delta: float, player: CharacterBody3D) -> void:
	if _toned:
		flight -= delta
		if not is_instance_valid(_home): # Something else has finished the vehicle first.
			_finish()
			return
		if _outside == null and flight <= OUTSIDE_LEAD: _show_from_outside(player)
		if _second == null and flight <= StrikeImpact.SEEN:
			_second = _prepare(Vector2(_home.global_position.x, _home.global_position.z), false, maxf(flight, 0.0))
			_second.strike_above(_home.global_position + Vector3.DOWN * 1.4) # The fire rises from its mark, so this wraps the hull.
		if flight <= 0.0 and not _burst: _destroy_home(player)
		if flight <= -SHOWN: _finish()
		return
	_waited += delta
	var recovery: Node = player.recovery
	if not player.is_player_dead:
		_open = 0.0 if recovery.visible else _open + delta # Hidden once the eyes are open.
		if _open < awake: return
		_toned = true
		flight = LAST_CALL
		if _approach == null: _compose(_along(DispatchNetwork.rules().strike_beat))
		_siren.stream = _approach
		_siren.volume_db = LOUD_DB + 5.0
		_siren.play(_run_up)
		return
	if recovery.awaiting_print() and not recovery.stalled:
		_home = RVConnection.resolve(recovery.station)
		_open = 0.0
		return
	_open += delta
	if _open >= DENIED_AFTER and (recovery.attempted or _waited >= PATIENCE): _finish()


## The vehicle that could print is what the last round is for, so its end is watched from outside.
func _show_from_outside(player: CharacterBody3D) -> void:
	var middle := _home.global_position + Vector3.UP * 1.2
	var space := _home.get_world_3d().direct_space_state
	var ignored := _actors()
	ignored.append(_home.get_rid())
	for panel in _panels(): ignored.append(panel.get_rid())
	var best := Vector3.ZERO
	var clearest := -1.0
	for i in 12:
		var heading := _home.global_rotation.y + deg_to_rad(40.0) + TAU * i / 12.0
		var place := middle + Vector3(sin(heading), 0, cos(heading)) * OUTSIDE.x
		place.y = maxf(middle.y, _ground(place.x, place.z)[0]) + OUTSIDE.y
		var query := PhysicsRayQueryParameters3D.create(middle + Vector3.UP * 1.5, place, 1, ignored)
		var hit := space.intersect_ray(query)
		var free := middle.distance_to(place if hit.is_empty() else hit.position)
		if free > clearest + 0.5:
			clearest = free
			best = place if hit.is_empty() else hit.position.lerp(middle, 0.06)
	_outside = Camera3D.new()
	_outside.fov = 62.0
	_outside.cull_mask = (player.camera.cull_mask | PlayerVisual.FULL_BODY_LAYER) & ~PlayerVisual.LOCAL_VIEW_LAYER
	_home.get_parent().add_child(_outside)
	_outside.look_at_from_position(best, middle)
	_outside.make_current()
	HUDVisibility.set_cinematic(player.get_viewport(), true)


func _panels() -> Array[Node]:
	return get_tree().get_nodes_in_group(Groups.MONSTER_DAMAGEABLE).filter(func(node: Node) -> bool: return node is RVStructurePanel and node.get_connected_rv() == _home)


## Nothing aboard is left that could print another body.
func _destroy_home(player: CharacterBody3D) -> void:
	_burst = true
	_siren.stop()
	_second.advance(0.001)
	player.recovery.watched = true
	var blast := DispatchNetwork.rules().blast()
	var origin := _home.global_position + Vector3.UP * 1.2
	var aboard := _vehicle(player) == _home
	BarrelExplosion.damage(_second, origin, _home, blast)
	player.blame(CAUSE)
	player.kill()
	if aboard and player.is_player_dead: _throw_out(player)
	for panel in _panels():
		if not panel.is_destroyed: panel.take_damage(panel.current_health)
	for device: Node in _home.get_equipment():
		if device is Item and not device.is_destroyed: device.take_damage(device.current_health)


## Nothing holds the body back, so it leaves the fire and comes down in front of the view.
func _throw_out(player: CharacterBody3D) -> void:
	var from := player.global_position + Vector3.UP
	var view := _outside.global_position if is_instance_valid(_outside) else from + _home.global_basis.x * OUTSIDE.x
	var ahead := (view - from).slide(Vector3.UP)
	var short := ahead.normalized() * maxf(ahead.length() - THROW_LANDS.y, 3.0)
	var ignored := _actors()
	ignored.append(_home.get_rid())
	for panel in _panels(): ignored.append(panel.get_rid())
	var way := short
	var best := -INF
	for side: float in [1.0, -1.0]:
		var path := short + ahead.normalized().cross(Vector3.UP) * THROW_LANDS.x * side
		var hit := player.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + path, 1, ignored))
		# A clear way counts first, then the side that lands farther from the hull.
		var local := _home.to_local(from + path)
		var score := local.distance_to(local.clamp(HULL.position, HULL.end))
		if not hit.is_empty(): score -= 100.0 * (1.0 - from.distance_to(hit.position) / path.length())
		if score <= best: continue
		best = score
		way = path
	var fall: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	var drop := maxf(from.y - _ground(from.x + way.x, from.z + way.z)[0], 0.0)
	var seconds := (THROW_UP + sqrt(THROW_UP * THROW_UP + 2.0 * fall * drop)) / fall
	# The death starts the ragdoll at the end of this frame.
	player.ragdoll_control.throw.call_deferred(way / seconds + Vector3.UP * THROW_UP, Vector3.UP.cross(way.normalized()) * THROW_SPIN, _home)


func _finish() -> void:
	_siren.stop()
	ending = RunEnding.begin(_player(), CAUSE, &"vehicle" if _toned else &"") # The last round was for the vehicle.


func _prepare(at: Vector2, dud: bool, lead: float) -> StrikeImpact:
	var item := StrikeImpact.new()
	add_child(item)
	var field := network.field()
	var height: float = _ground(at.x, at.y)[0]
	var apron := _apron(Vector3(at.x, height, at.y))
	var paved := apron > 0.02 or field != null and OpenRoad.contact(field.road_query(at.x, at.y), height) == OpenRoad.Contact.ASPHALT
	var level := func(x: float, z: float) -> Array:
		var ground := _ground(x, z)
		return [ground[0] + apron, ground[1]]
	item.setup(rng.randi() & 0x7fffffff, at, paved, dud, level, lead)
	rounds.append(item)
	var here := position_of(_player())
	for old: StrikeImpact in rounds.duplicate():
		if old == item or old.crater.global_position.distance_to(here) < KEEP: continue
		rounds.erase(old)
		old.queue_free()
	return item


## [height, normal] of the ground as built, or as planned where nothing is loaded.
func _ground(x: float, z: float) -> Array:
	var generator := network.get_parent().get_node_or_null("WorldGenerator")
	if generator != null:
		for entry: Dictionary in generator.active_chunks:
			var grid: TerrainGrid = entry.node.grid if is_instance_valid(entry.node) else null
			if grid != null and grid.probe(x, z): return [grid.height, grid.normal]
	var field := network.field()
	return [field.height_at(x, z) if field != null else 0.0, Vector3.UP]


## Height of a paved yard over the terrain below it.
func _apron(ground: Vector3) -> float:
	var world := _outdoors()
	if world == null: return 0.0
	var query := PhysicsRayQueryParameters3D.create(ground + Vector3.UP * LOW, ground, 1, _actors())
	var hit := world.direct_space_state.intersect_ray(query)
	return hit.position.y - ground.y if not hit.is_empty() and hit.collider is StaticBody3D and hit.normal.y > 0.9 else 0.0


## The roof, bridge or vehicle a round meets before the ground: {point, rv}, or empty.
func _in_the_way(ground: Vector3) -> Dictionary:
	var world := _outdoors()
	if world == null: return {}
	var query := PhysicsRayQueryParameters3D.create(ground + Vector3.UP * 160.0, ground + Vector3.UP * 0.4, 1, _actors())
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.position.y - ground.y < LOW: return {}
	return {"point": hit.position, "rv": RVConnection.resolve(hit.collider)}


func _actors() -> Array[RID]:
	var result: Array[RID] = []
	for group in [Groups.PLAYER, Groups.MONSTERS]:
		for node in get_tree().get_nodes_in_group(group):
			if node is CollisionObject3D: result.append(node.get_rid())
	return result


func _crowded(at: Vector3, player: CharacterBody3D) -> bool:
	if position_of(player).distance_to(at) < 3.0: return true
	return get_tree().get_nodes_in_group(Groups.CHASSIS).any(func(rv: Node3D) -> bool: return rv.global_position.distance_to(at) < 7.0)


func _harm(source: Node3D, origin: Vector3, rv: Node3D) -> void:
	var rules := DispatchNetwork.rules()
	_player().blame(CAUSE)
	BarrelExplosion.damage(source, origin, rv, rules.blast())
	for chassis in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not chassis is Chassis or not WorldEntities.same_world(source, chassis): continue
		for device: Node in chassis.get_equipment():
			if not device is Item: continue
			var amount := BarrelExplosion.falloff(origin.distance_to(device.global_position), rules.shell_full_damage_radius, rules.blast_radius, rules.equipment_damage)
			if amount <= 0.0 or not (chassis == rv or _in_sight(source, origin, device)): continue
			if device is CraftingStation or device is DispatchScreen: amount = minf(amount, device.current_health - 1.0)
			device.take_damage(amount)
	for monster in get_tree().get_nodes_in_group(Groups.MONSTERS):
		if not monster is Node3D or not monster.has_method("take_damage") or not WorldEntities.same_world(source, monster): continue
		var amount := BarrelExplosion.falloff(origin.distance_to(monster.global_position), rules.player_full_damage_radius, rules.blast_radius, rules.monster_damage)
		if amount > 0.0 and _in_sight(source, origin, monster): monster.take_damage(amount)


func _in_sight(source: Node3D, origin: Vector3, node: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(origin, node.global_position + node.global_basis.y * 0.2, 1, _actors())
	var hit := source.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == node or node.is_ancestor_of(hit.collider)


func _aboard(player: CharacterBody3D, rv: Node3D) -> bool:
	if is_instance_valid(player.seated_in) and RVConnection.resolve(player.seated_in) == rv: return true
	var audio := rv.get_node_or_null("Audio")
	return audio != null and audio.contains_cabin_point(player.global_position + Vector3.UP * 0.5)


## The blast wave rocks vehicles well beyond the reach of its damage. Aboard, the blow also comes
## through the hull itself, because the shell muffles the blast outside.
func _shake(origin: Vector3, dud: bool, player: CharacterBody3D) -> void:
	var rules := DispatchNetwork.rules()
	var aboard := _vehicle(player)
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not rv is Chassis or rv.get_world_3d() != _outdoors(): continue
		var local: Vector3 = rv.to_local(origin)
		var strength := (1.0 - local.distance_to(local.clamp(HULL.position, HULL.end)) / rules.shake_radius) * (DUD_SHAKE if dud else 1.0)
		if strength <= 0.0: continue
		# High on the side that faces the blast, so the body leans away before it settles.
		var struck: Vector3 = rv.to_global(Vector3(clampf(local.x, HULL.position.x, HULL.end.x), HULL.get_center().y, clampf(local.z, HULL.position.z, HULL.end.z)))
		rv.blast_wave(struck, (struck - origin).normalized(), strength, rules.shake_speed)
		if rv != aboard: continue
		_thud.volume_db = lerpf(-20.0, -2.0, strength)
		_thud.play()
		get_node("/root/Sfx").play(RATTLE, rv, rv.to_local(struck))


## Indoors a hit is a dull thud and dust off the ceiling.
func _feel(origin: Vector3, dud: bool, player: CharacterBody3D) -> void:
	if indoors(player) == null: return
	var near := 1.0 - clampf(position_of(player).distance_to(origin) / 90.0, 0.0, 1.0)
	_thud.volume_db = lerpf(-26.0, -9.0, near) - (12.0 if dud else 0.0)
	_thud.play()
	if dud: return
	var head := player.global_position + Vector3.UP * 0.5
	var query := PhysicsRayQueryParameters3D.create(head, head + Vector3.UP * 9.0, 1, [player.get_rid()])
	var ceiling := player.get_world_3d().direct_space_state.intersect_ray(query)
	if ceiling.is_empty(): return
	var dust := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	dust.mesh = quad
	dust.material_override = CLOUD._cloud_material(Color("8b8576"), 0.5)
	dust.material_override.set_shader_parameter("heat", 0.0)
	dust.emitting = false
	dust.one_shot = true
	dust.explosiveness = 0.7
	dust.amount = 60
	dust.lifetime = 3.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(2.6, 0.02, 2.6)
	dust.direction = Vector3.DOWN
	dust.spread = 12.0
	dust.initial_velocity_max = 0.5
	dust.gravity = Vector3(0, -1.5, 0)
	dust.scale_amount_min = 0.4
	dust.scale_amount_max = 1.6
	dust.color_ramp = CLOUD._alpha([0.0, 0.55, 0.35, 0.0])
	dust.finished.connect(dust.queue_free)
	player.get_parent().add_child(dust)
	dust.global_position = ceiling.position - Vector3.UP * 0.05
	dust.emitting = true


func _player() -> CharacterBody3D:
	return get_tree().get_first_node_in_group(Groups.PLAYER) as CharacterBody3D


func _outdoors() -> World3D:
	var world := network.get_parent() as Node3D
	return world.get_world_3d() if world != null else null


## The manager whose interior holds the player, or null in the open world.
static func indoors(player: Node) -> PoiInstanceManager:
	return player.get_viewport().get_parent() as PoiInstanceManager


## The player's place outdoors; inside a building, where they went in.
static func position_of(player: Node3D) -> Vector3:
	var manager := indoors(player)
	return manager.stream_anchor if manager != null else player.global_position


## In the open or in a vehicle, where the final round can reach the player.
func exposed(player: CharacterBody3D) -> bool:
	if indoors(player) != null: return false
	var head := player.global_position + Vector3.UP * 0.6
	var query := PhysicsRayQueryParameters3D.create(head + Vector3.UP * COVER, head + Vector3.UP * 160.0, 1, _actors())
	query.hit_from_inside = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or RVConnection.resolve(hit.collider) != null


## The vehicle the player is in, or null.
func _vehicle(player: CharacterBody3D) -> Chassis:
	if indoors(player) != null: return null
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if rv is Chassis and WorldEntities.same_world(rv, player) and _aboard(player, rv): return rv
	return null


## Leads a player on foot, or simply walking on would dodge every round.
func _travel(player: CharacterBody3D) -> Vector3:
	return Vector3.ZERO if indoors(player) != null else Vector3(player.velocity.x, 0, player.velocity.z)
