class_name StrikeControl
extends Node
## The strike on an overdue quota: the alarm on the body's own link, the rounds it warns of, and the
## final round that ends the run. DispatchNetwork owns one and keeps the countdown; this node owns
## everything heard, seen and harmed. Times here are real seconds.

enum Stage { OFF, SIREN, INCOMING, REPRINT }
enum LastRound { WAITING, PRINTING, STALLED, FALLING, HIT }
const SIREN := preload("res://assets/audio/strike/siren.wav")
const INCOMING := preload("res://assets/audio/strike/incoming.wav")
const THUD := preload("res://assets/audio/strike/thud.wav")
const NEAR := preload("res://assets/audio/attenuation/strike.tres")
const STEADY_DB := -22.0 ## The even pairs never change level: the alarm is in the body, so louder only means closer.
const LOUD_DB := -17.0 ## At the top pace.
const PAIR := 0.32 ## Closest interval for a whole pair. Tighter ones shorten both notes and the gap.
const NOTES: Array[Vector2] = [Vector2(0.0, 0.095), Vector2(0.148, 0.127)] ## Start and length of each note in siren.wav.
const FADE := 0.012 ## Release of a shortened note.
const PEAK_PAIRS := 4 ## Whole pairs at the top pace before the alarm ends.
const DROP: Array[float] = [0.045, 0.03] ## Scraps of the low note as the body link breaks up indoors.
const CABIN_BOOST_DB := 14.0 ## The shell muffles the whistle, yet a driver has to hear it start over the engine.
const PRINT_FIRST_GAP := 0.85 ## Seconds between pairs at the start of the body print.
const PRINT_QUIET_DB := -30.0
const PRINT_LOUD_DB := -12.0
const PRINT_SYNC_LIMIT := 0.25 ## Correct the playback cursor after a long frame or a jump in work.
const RESUME := 1.4 ## Silence after a hit.
const OUTDOORS := 2.5 ## Seconds in the open before the final round is sent.
const COVER := 1.5 ## Metres above the head that count as a roof.
const LOW := 0.9 ## Anything lower is ground, such as a paved yard.
const HULL := Chassis.CABIN
const AHEAD_SPREAD := 6.0 ## Metres to either side of the course for a round in front, so it stays in the windscreen.
const REAR := Vector2(2.5, 4.5) ## A hit on a vehicle comes through the roof this far behind its middle, away from the driver.
const DUD_SHAKE := 0.35 ## Share of the shaking a dud gives.
const RATTLE := preload("res://assets/audio/events/rv/panel_rattle.tres")
const KEEP := 420.0 ## Craters farther from every player are forgotten.
const PlayerVisual := preload("res://player/player_model_visual.gd")
const OUTSIDE := Vector2(13.0, 3.2) ## Distance and height of the view of the vehicle's end.
const OUTSIDE_LEAD := 0.9 ## Seconds before the hit that the view leaves the body.
const PARKED_HOLD := 0.25 ## A beat on the finished print after the gantry parks.
const SHOWN := 3.0 ## Seconds the vehicle burns before everything is cut. The body has landed by then.
const THROW_UP := 8.0 ## m/s upwards of a body blown out of the vehicle.
const THROW_LANDS := Vector2(3.2, 5.5) ## Where it comes down: metres beside the line to the view outside, and short of the view.
const THROW_SPIN := 5.0 ## rad/s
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
var outside_lead := OUTSIDE_LEAD
var rng := RandomNumberGenerator.new()
var _next := 0.0 ## Seconds until the next hit.
var _grace := 0.0 ## Seconds before anyone who could be aimed at is fair game.
var _graces: Dictionary[int, float] = {} ## The same for each player.
var _mark: CharacterBody3D ## Whom the round on its way is meant for.
var _open := 0.0
var _beat := 0.0
var _lost := false ## Every living player is in a building, where the network cannot place the body.
var _muffled := false ## The player at this machine is in one.
var _cut: AudioStreamWAV ## The ordinary warning, ending by itself after PEAK_PAIRS.
var _whistle := 0.0 ## Seconds before the hit that the whistle starts, fixed for each round to stay on the beat.
var _run_up := 0.0 ## Seconds of acceleration at the start of _cut.
var _waited := 0.0
var _last_round := LastRound.WAITING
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
var _replica := false
var _hosting := false
var _round_number := 0
var _shown_rounds: Dictionary[int, StrikeImpact] = {}
var _alarm_at := -INF
var _print_elapsed := 0.0
var _print_duration := 0.0
var _sound_stamp := 0.0
var _sound_flight := 0.0
var _sound_target := Vector2.ZERO
var _sound_height := 0.0


func _init() -> void:
	name = "StrikeControl"
	rng.randomize()


func _ready() -> void:
	_replica = Coop.guest()
	_hosting = Coop.hosting()
	_siren.bus = &"Self"
	_thud.bus = &"Effects"
	_thud.stream = THUD
	_incoming.stream = INCOMING
	NEAR.apply(_incoming)
	for player: Node in [_siren, _thud, _incoming]: add_child(player)


func _process(delta: float) -> void:
	if _replica:
		_show_strike(delta)
		return
	for item in rounds:
		if _hosting and (item == _round or item == _second): item.approach(delta)
		else: item.advance(delta)
	if _hosting:
		_alarm_at = -INF
		_print_duration = 0.0
	var quota := network.dispatch.quota if network.dispatch != null else null
	var crew := _crew()
	if quota == null or not quota.under_strike() or crew.is_empty():
		if stage != Stage.OFF: stand_down()
		return
	if is_instance_valid(ending): return
	var dead: bool = crew[0].is_player_dead # The living come first, so nobody is left.
	var abroad: Array[CharacterBody3D] = crew.filter(func(player: CharacterBody3D) -> bool: return not inside(player))
	_count_graces(delta, crew if abroad.is_empty() else abroad)
	if stage == Stage.OFF:
		stage = Stage.SIREN
		_next = DispatchNetwork.rules().first_round
		_beat = 0.0
		_cut = null
		_lost = abroad.is_empty()
		_muffled = _inside_here()
	if stage != Stage.REPRINT:
		if _muffled != _inside_here(): _muffle(not _muffled)
		if _lost != abroad.is_empty(): _track(not _lost)
	match stage:
		Stage.SIREN: _sound_siren(delta, quota, abroad, dead)
		Stage.INCOMING: _fly(delta, quota, crew)
		Stage.REPRINT: _watch_reprint(delta)


## Audio follows the host's timers, mixed for the player at this machine.
func net_state() -> Dictionary:
	var stamp: float = Coop.session.bodies.clock
	return {"stage": stage, "last": _last_round, "final": final, "alarm": _alarm_at,
		"print": Vector2(snappedf(_print_elapsed, 0.05), _print_duration),
		"flight": [stamp, snappedf(flight, 0.01), target, snappedf(_sound_height, 0.01)] if stage == Stage.INCOMING or
			stage == Stage.REPRINT and _last_round == LastRound.FALLING else []}


func apply_net_state(state: Dictionary) -> void:
	var previous := stage
	var previous_last := _last_round
	stage = state.get("stage", stage)
	final = state.get("final", final)
	_last_round = state.get("last", _last_round)
	_alarm_at = state.get("alarm", _alarm_at)
	if stage != previous:
		_siren.stop()
		_cut = null
		if stage != Stage.INCOMING: _incoming.stop()
	if state.has("print"):
		_print_elapsed = state.print.x
		_print_duration = state.print.y
		if _last_round == LastRound.PRINTING and previous_last != LastRound.PRINTING and _print_duration > 0.0:
			_siren.stream = _compose_print(_print_duration)
	if state.has("flight") and not state.flight.is_empty():
		_sound_stamp = state.flight[0]
		_sound_flight = state.flight[1]
		_sound_target = state.flight[2]
		_sound_height = state.flight[3]
	if _last_round == LastRound.STALLED and previous_last == LastRound.PRINTING:
		_siren.stream = _clip(_print_peak())
		_siren.volume_db = PRINT_LOUD_DB
		_siren.play()
	if _last_round == LastRound.HIT and previous_last == LastRound.FALLING: _incoming.stop()


func _host_play() -> float:
	var play: float = Coop.session.bodies.link_of(Coop.session.HOST).play
	return play


func _show_strike(delta: float) -> void:
	for item in rounds:
		if item._hit: item.advance(delta)
		else: item.approach(delta)
	if stage == Stage.OFF or _mine() == null: return
	var play := _host_play()
	if stage != Stage.REPRINT:
		if _muffled != _inside_here(): _muffle(_inside_here())
		if _alarm_at != -INF:
			_alarm(delta, _alarm_at - play if is_finite(play) else INF)
		elif not _muffled: _siren.stop()
		if stage == Stage.INCOMING:
			flight = _sound_flight + (_sound_stamp - play if is_finite(play) else 0.0)
			target = _sound_target
			_sound_incoming()
	elif _last_round == LastRound.PRINTING:
		if _print_duration > 0.0: _sound_print(_print_elapsed, _print_duration)
		else: _siren.stop()
	elif _last_round == LastRound.FALLING:
		flight = _sound_flight + (_sound_stamp - play if is_finite(play) else 0.0)
		_incoming.global_position = Vector3(_sound_target.x, _sound_height + 2.0 + 14.0 * maxf(flight, 0.0), _sound_target.y)
		_incoming.bus = &"Effects"
		_incoming.volume_db = 0.0
		if flight > 0.0 and not _incoming.playing: _incoming.play(maxf(0.0, INCOMING.get_length() - flight))


## Everyone alive, or everyone once nobody is.
func _crew() -> Array[CharacterBody3D]:
	var result: Array[CharacterBody3D] = []
	var living := Players.living(self)
	for player in living if not living.is_empty() else Players.all(self):
		if player is CharacterBody3D: result.append(player)
	return result


func _count_graces(delta: float, candidates: Array[CharacterBody3D]) -> void:
	for player in Players.all(self):
		var id := player.get_instance_id()
		_graces[id] = DispatchNetwork.rules().reprint_grace if player.get("is_player_dead") == true else maxf(0.0, _graces.get(id, 0.0) - delta)
	_grace = INF
	for player in candidates: _grace = minf(_grace, _graces[player.get_instance_id()])


## The body at this machine. Only it hears the alarm and the whistle, and feels the blow.
func _mine() -> CharacterBody3D:
	return Players.local(self) as CharacterBody3D


func _inside_here() -> bool:
	var mine := _mine()
	return mine != null and inside(mine)


## A delivery or a corrected record calls everything off, also the round in the air.
func stand_down() -> void:
	stage = Stage.OFF
	final = false
	_siren.stop()
	_incoming.stop()
	if is_instance_valid(_round):
		if _hosting: Coop.tell(self, &"forget_round", [_round.replica_id])
		rounds.erase(_round)
		_round.queue_free()
	_round = null
	_following = false


## Walls hide the body: its alarm breaks off.
func _muffle(muffled: bool) -> void:
	_muffled = muffled
	_siren.stop()
	if not muffled or _mine().is_player_dead: return
	_siren.stream = _breaking_up()
	_siren.volume_db = STEADY_DB
	_siren.play()


## No round is aimed while nobody can be placed. Once anyone is outdoors the alarm returns at once,
## with a few even pairs and a whole acceleration before the next round.
func _track(lost: bool) -> void:
	_lost = lost
	if lost:
		if not _muffled: _siren.stop() # Its own body lies outdoors, and nobody living is there to warn.
		return
	_beat = 0.0
	if stage != Stage.SIREN: return # A round already on its way keeps its own timing.
	_cut = null
	var rules := DispatchNetwork.rules()
	_next = maxf(_next, maxf(warning(), _along(rules.strike_lead)) + 2.0 * _along(rules.strike_beat))


## 0 at the authorization, 1 at the final strike.
func progress() -> float:
	return clampf(1.0 - network.strike_seconds() / maxf(network.strike_length(), 0.001), 0.0, 1.0)


func _along(pair: Vector2) -> float:
	return lerpf(pair.x, pair.y, progress())


func _sound_siren(delta: float, quota: DispatchQuota, abroad: Array[CharacterBody3D], dead: bool) -> void:
	var rules := DispatchNetwork.rules()
	var last := quota.phase == DispatchQuota.Phase.FINAL
	if last and dead:
		_close_unit()
		return
	if _lost:
		_open = 0.0
		return
	if last:
		var bare := abroad.find_custom(exposed)
		_open = _open + delta if bare >= 0 else 0.0
		_alarm(delta, rules.final_lead + OUTDOORS - _open if _open > 0.0 else INF)
		if _open >= OUTDOORS: launch(abroad[bare], true)
		return
	_next -= delta
	var lead := _along(rules.strike_lead)
	if dead: _siren.stop()
	# No acceleration towards a round the final strike would replace.
	else: _alarm(delta, _next if network.strike_seconds() > _next else INF)
	if dead or _grace > 0.0: _next = maxf(_next, _grace + lead) # Lock after the grace, yet accelerate towards it in full.
	elif _next <= lead and network.strike_seconds() > lead: launch(_pick(abroad), false)


## Anyone outdoors whose grace is over.
func _pick(abroad: Array[CharacterBody3D]) -> CharacterBody3D:
	var fair: Array[CharacterBody3D] = abroad.filter(func(player: CharacterBody3D) -> bool: return _graces[player.get_instance_id()] <= 0.0)
	return fair[0] if fair.size() == 1 else fair[rng.randi_range(0, fair.size() - 1)]


## Even pairs, then one clip that accelerates to the top pace. It ends on a whole pair, rests a few beats
## and leaves the whistle alone, so its direction is clear.
func _alarm(delta: float, left: float) -> void:
	if _hosting: _alarm_at = snappedf(Coop.session.bodies.clock + left, 0.05) if is_finite(left) else INF
	_beat -= delta
	var rules := DispatchNetwork.rules()
	var base := _along(rules.strike_beat)
	if _cut == null: _compose(base)
	var until_run := left - warning()
	# The beat runs on for the others while this body is dead or behind walls.
	var mine := _mine()
	var silent: bool = mine == null or _muffled or mine.is_player_dead
	if silent and not _muffled: _siren.stop()
	if until_run <= 0.0:
		if silent: return
		_siren.volume_db = lerpf(STEADY_DB, LOUD_DB, minf(-until_run / _run_up, 1.0))
		if -until_run >= _cut.get_length():
			# The clip ends by itself on its last whole pair, unless playback has fallen behind.
			if _siren.stream != _cut or left <= _whistle: _siren.stop()
			return
		if _siren.stream != _cut or not _siren.playing:
			_siren.stream = _cut
			_siren.play(-until_run)
		return
	# Spread the even pairs so the last one leads straight into the acceleration.
	if _beat > 0.0 or until_run < base * 0.5: return
	_beat = base if is_inf(until_run) else until_run / roundi(until_run / base)
	if silent: return
	_siren.stream = SIREN
	_siren.volume_db = STEADY_DB
	_siren.play()


## Seconds from the first accelerating pair to the hit.
func warning() -> float:
	var rules := DispatchNetwork.rules()
	if _cut == null: _compose(_along(rules.strike_beat))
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


func _peak_time() -> float:
	return PEAK_PAIRS * DispatchNetwork.rules().strike_top_gap


func _print_ramp(elapsed: float, duration: float) -> float:
	return clampf(elapsed / maxf(duration - _peak_time(), 0.001), 0.0, 1.0)


func _print_pair_gap(elapsed: float, duration: float) -> float:
	var top := DispatchNetwork.rules().strike_top_gap
	return PRINT_FIRST_GAP * pow(top / PRINT_FIRST_GAP, _print_ramp(elapsed, duration))


## Assemble one sample-accurate sequence on the recipe's work clock. Fit whole pairs before the peak.
func _compose_print(duration: float) -> AudioStreamWAV:
	var ramp := maxf(0.0, duration - _peak_time())
	var gaps: Array[float] = []
	var elapsed := 0.0
	while elapsed < ramp:
		var gap := _print_pair_gap(elapsed, duration)
		gaps.append(gap)
		elapsed += gap
	var data := PackedByteArray()
	for gap in gaps: data.append_array(_pair(gap * ramp / elapsed))
	data.append_array(_print_peak())
	return _clip(data)


func _print_peak() -> PackedByteArray:
	var data := PackedByteArray()
	var held := _pair(DispatchNetwork.rules().strike_top_gap)
	for i in PEAK_PAIRS: data.append_array(held)
	return data


func _clip(data: PackedByteArray) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = SIREN.mix_rate
	clip.data = data
	return clip


## One pair of PCM16 samples filling `seconds`, at its original pitch.
func _pair(seconds: float) -> PackedByteArray:
	var rate := SIREN.mix_rate
	var shorten := minf(seconds / PAIR, 1.0)
	var data := PackedByteArray()
	for note in NOTES:
		data.append_array(_silence(roundi(note.x * shorten * rate) * 2 - data.size()))
		data.append_array(_note(note, note.y * shorten))
	data.append_array(_silence(roundi(seconds * rate) * 2 - data.size()))
	return data


## The first `seconds` of a note, faded out at the end.
func _note(note: Vector2, seconds: float) -> PackedByteArray:
	var rate := SIREN.mix_rate
	var fade := int(FADE * rate)
	var from := roundi(note.x * rate)
	var length := int(seconds * rate)
	var piece := SIREN.data.slice(from * 2, (from + length) * 2)
	for i in fade:
		var at := (length - 1 - i) * 2
		piece.encode_s16(at, piece.decode_s16(at) * i / fade)
	return piece


## A pair whose low note breaks into scraps and never finishes.
func _breaking_up() -> AudioStreamWAV:
	var data := _note(NOTES[0], NOTES[0].y)
	for scrap in DROP:
		data.append_array(_silence(roundi(scrap * SIREN.mix_rate) * 2))
		data.append_array(_note(NOTES[1], scrap))
	return _clip(data)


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
	_mark = player
	_open = 0.0
	if _cut == null: _compose(_along(rules.strike_beat))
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


func _fly(delta: float, quota: DispatchQuota, crew: Array[CharacterBody3D]) -> void:
	flight -= delta
	if not is_instance_valid(_mark): _mark = crew[0]
	if final:
		_turn(crew)
		var here := position_of(_mark)
		target = Vector2(here.x, here.z)
	elif _following:
		if _vehicle(_mark) != _carrier or flight <= StrikeImpact.SEEN: _commit()
		else: target = _place(_beside, 0.0)
	if crew[0].is_player_dead: _siren.stop()
	elif flight > 0.0 and not _lost: _alarm(delta, flight)
	_sound_incoming()
	if final and _round == null and flight <= StrikeImpact.SEEN: _round = _prepare(target, false, maxf(flight, 0.0))
	if flight <= 0.0: _land(quota)


## When the one it follows dies or finds cover, the final round turns to somebody still in the open.
func _turn(crew: Array[CharacterBody3D]) -> void:
	if crew.size() == 1 and crew[0] == _mark or _mark in crew and exposed(_mark): return
	var bare := crew.find_custom(exposed)
	if bare >= 0: _mark = crew[bare]
	elif _mark not in crew: _mark = crew[0]


func _sound_incoming() -> void:
	var player := _mine()
	if _hosting: _sound_height = _ground(target.x, target.y)[0]
	if player == null or flight > _whistle or flight <= 0.0: return
	if inside(player):
		_incoming.stop()
		return
	var height: float = _sound_height if _replica or _hosting else _ground(target.x, target.y)[0]
	_incoming.global_position = Vector3(target.x, height + 2.0 + 14.0 * flight, target.y)
	var sfx := get_node("/root/Sfx")
	_incoming.bus = sfx.bus_at(_incoming.global_position, player.get_world_3d())
	_incoming.volume_db = CABIN_BOOST_DB if sfx.bus_at(position_of(player), player.get_world_3d()) == &"Cabin" else 0.0
	if not _incoming.playing: _incoming.play(maxf(0.0, INCOMING.get_length() - flight))


func _land(quota: DispatchQuota) -> void:
	_siren.stop()
	_incoming.stop()
	stage = Stage.SIREN
	_beat = RESUME
	_cut = null
	_next = _along(DispatchNetwork.rules().strike_interval)
	var item := _round
	_round = null
	var middle: Vector3 = Vector3(target.x, _ground(target.x, target.y)[0], target.y) if final else item.crater.global_position
	var above := _in_the_way(middle)
	var rv: Node3D = above.get("rv")
	if item.dud and (not above.is_empty() or _crowded(middle)):
		# A dud is a solid obstacle, so it never stands inside something.
		rounds.erase(item)
		if _hosting: Coop.tell(self, &"forget_round", [item.replica_id])
		item.queue_free()
		item = _prepare(target, false, 0.0)
	var origin := middle + Vector3.UP * 0.6
	if not above.is_empty():
		item.strike_above(above.point)
		origin = above.point + Vector3.UP * 0.3 # Outside, so whatever it met shields the people under it.
	item.advance(maxf(-item.time, 0.0) + 0.001 if _hosting else 0.001)
	if not item.dud: _harm(item, origin, rv)
	_shake(origin, item.dud)
	if _hosting: Coop.tell(self, &"show_impact", [item.replica_id, item._target, item.bare, origin, true])
	if not final: return
	final = false
	if not exposed(_mark) and not _mark.is_player_dead: return # They reached cover; the next one waits for them.
	_close_unit()


## The network has written the unit off, and everyone in it. The fabricator still prints, because the network cannot stop it.
func _close_unit() -> void:
	_home = null
	var players := Players.all(self)
	for player in players: player.recovery.condemned = true
	network.dispatch.quota.lose()
	for player in players:
		player.blame(CAUSE)
		player.kill()
	# A protected operator needs no reprint to identify the vehicle for the last round.
	var player := _crew()[0]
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
	_last_round = LastRound.WAITING
	_second = null
	_burst = false
	if not player.is_player_dead and is_instance_valid(_home): _send_last_round(0.0)


## The print the last round waits for: a finished body, else the one being printed, else any order.
func _last_print() -> Node:
	var found: Node
	var best := -1
	for player in Players.all(self):
		var recovery: Node = player.recovery
		var station := recovery.station as CraftingStation
		var worth := 0
		if is_instance_valid(station):
			if is_instance_valid(recovery.final_body): worth = 3
			elif not station.jobs.is_empty(): worth = 2 if station.jobs[0].id == recovery.job_id else 1
		if worth > best:
			best = worth
			found = recovery
	return found


## The final print and the last hit are shown without handing back to the player camera.
func _watch_reprint(delta: float) -> void:
	if _last_round >= LastRound.FALLING:
		flight -= delta
		if not is_instance_valid(_home):
			_finish()
			return
		if flight > 0.0: _incoming.global_position = _home.global_position + Vector3.UP * (2.0 + 14.0 * flight)
		if _hosting and flight > 0.0: _last_round_sound()
		if _outside == null and flight <= outside_lead:
			for player in Players.all(self): player.recovery.hold_for_final_impact()
			_show_from_outside()
		if _second == null and flight <= StrikeImpact.SEEN:
			# The fire rises from its mark, so the last round aims under the hull.
			_second = _prepare(Vector2(_home.global_position.x, _home.global_position.z), false, maxf(flight, 0.0),
				_home.global_position + Vector3.DOWN * 1.4)
		if flight <= 0.0 and _last_round == LastRound.FALLING: _destroy_home()
		if flight <= -SHOWN: _finish()
		return
	if _last_round == LastRound.STALLED:
		flight -= delta
		if flight <= 0.0: _send_last_round(0.0)
		return
	var recovery := _last_print()
	var station := recovery.station as CraftingStation
	if is_instance_valid(station) and is_instance_valid(recovery.final_body):
		_siren.stop()
		_home = RVConnection.resolve(station)
		if not is_instance_valid(_home): _finish()
		elif station.get_node("Details").is_parked(): _send_last_round(PARKED_HOLD)
		return
	if is_instance_valid(station) and is_instance_valid(recovery.observer) and not station.jobs.is_empty():
		var job := station.jobs[0]
		var blocked := not station.can_operate() or not station.work_blockage.is_empty()
		if job.id == recovery.job_id:
			_home = RVConnection.resolve(station)
			var duration := RecipeCatalog.find(CraftingStation.BODY).duration
			var elapsed := duration - float(job.remaining)
			if blocked and elapsed > 0.0 and is_instance_valid(_home):
				station.strike_hold = CraftingStation.StrikeHold.STALLED
				_last_round = LastRound.STALLED
				flight = _peak_time()
				_siren.stream = _clip(_print_peak())
				_siren.volume_db = PRINT_LOUD_DB
				_siren.play()
				return
			if not blocked and elapsed > 0.0:
				_sound_print(elapsed, duration)
		if not blocked:
			_open = 0.0
			return
	_siren.stop()
	_waited += delta
	_open += delta
	var attempted := Players.all(self).all(func(player: Node3D) -> bool: return player.recovery.attempted)
	if _open >= DENIED_AFTER and (attempted or _waited >= PATIENCE): _finish()


func _sound_print(elapsed: float, duration: float) -> void:
	if _hosting:
		_print_elapsed = elapsed
		_print_duration = duration
	var starting := _last_round != LastRound.PRINTING
	if starting:
		_last_round = LastRound.PRINTING
		_siren.stream = _compose_print(duration)
	_siren.volume_db = lerpf(PRINT_QUIET_DB, PRINT_LOUD_DB, _print_ramp(elapsed, duration))
	if elapsed < _siren.stream.get_length() and (starting or absf(_siren.get_playback_position() - elapsed) > PRINT_SYNC_LIMIT):
		_siren.play(elapsed)


func _send_last_round(hold: float) -> void:
	_siren.stop()
	if not is_instance_valid(_home):
		_finish()
		return
	_last_round = LastRound.FALLING
	flight = outside_lead + hold
	if _hosting: _last_round_sound()
	_incoming.global_position = _home.global_position + Vector3.UP * (2.0 + 14.0 * flight)
	_incoming.bus = &"Effects"
	_incoming.volume_db = 0.0
	_incoming.play(maxf(0.0, INCOMING.get_length() - flight))


func _last_round_sound() -> void:
	var at := _home.global_position
	target = Vector2(at.x, at.z)
	_sound_height = at.y


## The vehicle that could print is what the last round is for, so its end is watched from outside.
func _show_from_outside() -> void:
	var player := _mine()
	if player == null: return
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
	show_outside(best, middle)
	if _hosting: Coop.tell(self, &"show_outside", [best, middle])


func show_outside(at: Vector3, middle: Vector3) -> void:
	var player := _mine()
	if player == null or is_instance_valid(_outside): return
	_outside = Camera3D.new()
	_outside.fov = 62.0
	_outside.cull_mask = (player.camera.cull_mask | PlayerVisual.FULL_BODY_LAYER) & ~PlayerVisual.LOCAL_VIEW_LAYER
	var parent := network.get_parent() if _replica else _home.get_parent()
	parent.add_child(_outside)
	_outside.look_at_from_position(at, middle)
	_outside.make_current()
	if _replica:
		player.recovery.hold_for_final_impact()
		var manager := indoors(player)
		if manager != null: manager.show_recovery_camera(true)
	HUDVisibility.set_cinematic(player.get_viewport(), true)


func _panels() -> Array[Node]:
	return get_tree().get_nodes_in_group(Groups.MONSTER_DAMAGEABLE).filter(func(node: Node) -> bool: return node is RVStructurePanel and node.get_connected_rv() == _home)


## Nothing aboard is left that could print another body.
func _destroy_home() -> void:
	_last_round = LastRound.HIT
	_burst = true
	_siren.stop()
	_incoming.stop()
	_second.advance(maxf(0.0, -_second.time) + 0.001)
	if _hosting: Coop.tell(self, &"show_impact", [_second.replica_id, _second._target, true, _second._target, false])
	var blast := DispatchNetwork.rules().blast()
	var origin := _home.global_position + Vector3.UP * 1.2
	var players := Players.all(self)
	var thrown: Dictionary[Node3D, Vector3] = {}
	for player in players:
		if player.recovery.take_final_body():
			network.deaths += 1
			thrown[player] = player.global_position
		elif players.size() > 1 and player.ragdoll_control.active and WorldEntities.same_world(player, _home):
			# Only one body is finished in time. Teammates lying dead aboard go out with it.
			var remains: Vector3 = player.ragdoll_control.bodies["pelvis"].global_position
			if HULL.has_point(_home.to_local(remains)): thrown[player] = remains
	BarrelExplosion.damage(_second, origin, _home, blast)
	for player in thrown: _throw_out(player, thrown[player])
	for panel in _panels():
		if not panel.is_destroyed: panel.take_damage(panel.current_health)
	for device: Node in _home.get_equipment():
		if device is Item and not device.is_destroyed: device.take_damage(device.current_health)


## Nothing holds the body back, so it leaves the fire and comes down in front of the view.
func _throw_out(player: Node3D, at: Vector3) -> void:
	var from := at + Vector3.UP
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
	player.ragdoll_control.throw(way / seconds + Vector3.UP * THROW_UP, Vector3.UP.cross(way.normalized()) * THROW_SPIN, _home)


func _finish() -> void:
	_siren.stop()
	_incoming.stop()
	var mine := _mine()
	ending = RunEnding.begin(mine if mine != null else _crew()[0], CAUSE, &"vehicle" if _last_round >= LastRound.FALLING else &"")


func _prepare(at: Vector2, dud: bool, lead: float, above := Vector3.INF) -> StrikeImpact:
	var item := StrikeImpact.new()
	add_child(item)
	var field := network.field()
	var height: float = _ground(at.x, at.y)[0]
	var apron := _apron(Vector3(at.x, height, at.y))
	var paved := apron > 0.02 or field != null and OpenRoad.contact(field.road_query(at.x, at.y), height) == OpenRoad.Contact.ASPHALT
	var level := func(x: float, z: float) -> Array:
		var ground := _ground(x, z)
		return [ground[0] + apron, ground[1]]
	var seed_value := rng.randi() & 0x7fffffff
	item.each_machine = _hosting
	item.setup(seed_value, at, paved, dud, level, lead)
	if above.is_finite(): item.strike_above(above)
	if _hosting:
		_round_number += 1
		item.replica_id = _round_number
		Coop.tell(self, &"show_round", [item.replica_id, seed_value, item.crater.position, item.crater.basis.y,
			paved, dud, apron, lead, Coop.session.bodies.clock, above])
	rounds.append(item)
	var players := Players.all(self)
	for old: StrikeImpact in rounds.duplicate():
		if old == item or players.any(func(player: Node3D) -> bool: return old.crater.global_position.distance_to(position_of(player)) < KEEP): continue
		rounds.erase(old)
		if _hosting: Coop.tell(self, &"forget_round", [old.replica_id])
		old.queue_free()
	return item


func show_round(id: int, seed_value: int, center: Vector3, normal: Vector3, paved: bool,
		dud: bool, apron: float, lead: float, stamp: float, above: Vector3) -> void:
	if _shown_rounds.has(id): return
	var level := func(x: float, z: float) -> Array:
		if x == center.x and z == center.z: return [center.y, normal]
		var ground := _ground(x, z)
		return [ground[0] + apron, ground[1]]
	var play := _host_play()
	var item := StrikeImpact.new()
	item.each_machine = true
	item.replica_id = id
	add_child(item)
	item.setup(seed_value, Vector2(center.x, center.z), paved, dud, level, maxf(0.001, lead - maxf(0.0, play - stamp)) if is_finite(play) else lead)
	if above.is_finite(): item.strike_above(above)
	rounds.append(item)
	_shown_rounds[id] = item


func forget_round(id: int) -> void:
	if not _shown_rounds.has(id): return
	var item := _shown_rounds[id]
	_shown_rounds.erase(id)
	rounds.erase(item)
	item.queue_free()


func show_impact(id: int, at: Vector3, above: bool, origin: Vector3, shake: bool) -> void:
	var item: StrikeImpact = _shown_rounds.get(id)
	if not is_instance_valid(item) or item._hit: return
	if above: item.strike_above(at)
	item.advance(maxf(-item.time, 0.0) + 0.001)
	_incoming.stop()
	_siren.stop()
	_alarm_at = -INF
	if shake:
		stage = Stage.SIREN
		_shake(origin, item.dud)
	else: _last_round = LastRound.HIT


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


func _crowded(at: Vector3) -> bool:
	if Players.all(self).any(func(player: Node3D) -> bool: return position_of(player).distance_to(at) < 3.0): return true
	return get_tree().get_nodes_in_group(Groups.CHASSIS).any(func(rv: Node3D) -> bool: return rv.global_position.distance_to(at) < 7.0)


func _harm(source: Node3D, origin: Vector3, rv: Node3D) -> void:
	var rules := DispatchNetwork.rules()
	for player in Players.all(self):
		if player.has_method("blame"): player.blame(CAUSE)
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
func _shake(origin: Vector3, dud: bool) -> void:
	var rules := DispatchNetwork.rules()
	var mine := _mine()
	var aboard := _vehicle(mine) if mine != null else null
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not rv is Chassis or rv.get_world_3d() != _outdoors(): continue
		var local: Vector3 = rv.to_local(origin)
		var strength := (1.0 - local.distance_to(local.clamp(HULL.position, HULL.end)) / rules.shake_radius) * (DUD_SHAKE if dud else 1.0)
		if strength <= 0.0: continue
		# High on the side that faces the blast, so the body leans away before it settles.
		var struck: Vector3 = rv.to_global(Vector3(clampf(local.x, HULL.position.x, HULL.end.x), HULL.get_center().y, clampf(local.z, HULL.position.z, HULL.end.z)))
		if not _replica: rv.blast_wave(struck, (struck - origin).normalized(), strength, rules.shake_speed)
		if rv != aboard: continue
		if _replica and is_instance_valid(mine.seated_in) and mine.seated_in.has_method("cabin_impact"):
			mine.seated_in.cabin_impact((origin - struck).normalized(), strength)
			mine.seated_in.cabin_shake(strength)
		_thud.volume_db = lerpf(-20.0, -2.0, strength)
		_thud.play()
		get_node("/root/Sfx").play(RATTLE, rv, rv.to_local(struck), 0.0, _hosting or _replica)


func _outdoors() -> World3D:
	var world := network.get_parent() as Node3D
	return world.get_world_3d() if world != null else null


## The manager whose interior holds the player, or null in the open world.
static func indoors(player: Node) -> PoiInstanceManager:
	return player.get_viewport().get_parent() as PoiInstanceManager


## Out of the strike's reach: in an interior, or in the intact rooms of a station that stands in the open world.
static func inside(player: Node3D) -> bool:
	return indoors(player) != null or StationFloors.enclosing(player) != null


## The player's place outdoors; inside a building, where they went in.
static func position_of(player: Node3D) -> Vector3:
	var manager := indoors(player)
	return manager.stream_anchor if manager != null else player.global_position


## In the open or in a vehicle, where the final round can reach the player.
func exposed(player: CharacterBody3D) -> bool:
	if inside(player): return false
	var head := player.global_position + Vector3.UP * 0.6
	var query := PhysicsRayQueryParameters3D.create(head + Vector3.UP * COVER, head + Vector3.UP * 160.0, 1, _actors())
	query.hit_from_inside = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or RVConnection.resolve(hit.collider) != null


## The vehicle the player is in, or null.
func _vehicle(player: CharacterBody3D) -> Chassis:
	if inside(player): return null
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if rv is Chassis and WorldEntities.same_world(rv, player) and _aboard(player, rv): return rv
	return null


## Leads a player on foot, or simply walking on would dodge every round.
func _travel(player: CharacterBody3D) -> Vector3:
	return Vector3(player.velocity.x, 0, player.velocity.z)
