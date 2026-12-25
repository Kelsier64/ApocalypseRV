extends RefCounted
class_name SignalProgrammes
## What the signals in reach are playing. The receiver owns one and runs its clock, so a programme
## moves on whether or not anyone listens. Lasts for the session and is never saved.

static var _rules: SignalProfile
var clock := 0.0
var bulletins: Dictionary[String, Dictionary] = {} ## SignalBulletins records of the ordinary signals heard of.
var _seed: int
var _schedules: Dictionary[String, SignalSchedule] = {}
var _signed_on: Dictionary[String, float] = {} ## Repaired stations and when their programme began.
var _reports: Dictionary[String, Dictionary] = {} ## A station's latest report, read once per turn.


static func rules() -> SignalProfile:
	if _rules == null: _rules = load("res://core/audio/signal_profile.tres")
	return _rules


func _init(world_seed := 0) -> void:
	_seed = world_seed


## Takes the records that came with the receiver's sources.
func publish(sources: Array) -> void:
	for source: Dictionary in sources:
		if source.has("bulletin"): bulletins[source.id] = source.bulletin


## A repaired station starts with its report, then a song, once the player is outside to hear it.
func sign_on(network: DispatchNetwork) -> void:
	if network == null or network.dispatch == null: return
	for id: String in network.dispatch.quota.repaired:
		if not _signed_on.has(id): _signed_on[id] = clock


## The segment on the air, or null for a signal without a programme, like a dead station's beacon.
func now(id: String, network: DispatchNetwork) -> SignalSchedule.Segment:
	var schedule := _schedule(id, network)
	return schedule.at(clock) if schedule != null else null


func _schedule(id: String, network: DispatchNetwork) -> SignalSchedule:
	var station := RelayDirectory.region_key(id) != null
	if station:
		if network == null or not network.broadcasting(id): return null
		if network.dispatch.quota.repaired.has(id) and not _signed_on.has(id): return null
	elif not bulletins.has(id): return null
	if not _schedules.has(id):
		if not station: play(id, bulletins[id].programme).long_gaps = bulletins[id].get("topic") == SignalBulletins.Topic.ROSTER
		else:
			play(id, SignalSchedule.Kind.REPORT)
			if _signed_on.has(id): _schedules[id].begin(_signed_on[id], 0, true)
	return _schedules[id]


## Gives a signal a programme.
func play(id: String, programme: SignalSchedule.Kind) -> SignalSchedule:
	_schedules[id] = SignalSchedule.new(_seed, id, programme, rules(), _length(id, programme))
	return _schedules[id]


func _length(id: String, programme: SignalSchedule.Kind) -> float:
	match programme:
		SignalSchedule.Kind.REPORT: return rules().report_slot
		SignalSchedule.Kind.MORSE: return Morse.duration(SignalBulletins.morse(_seed, id, rules())) / SignalBulletins.PITCH
		SignalSchedule.Kind.FAULT: return SignalBulletins.duration(SignalBulletins.fault(_seed, id, rules()))
	return SignalBulletins.duration(_message(id))


func _message(id: String) -> PackedStringArray:
	return bulletins[id].lines if bulletins.get(id, {}).has("lines") else SignalBulletins.wartime(_seed, id, rules(), true)


## The sound of a segment that speaks, as SupervisorVoice.record gives it.
func speech(id: String, segment: SignalSchedule.Segment, network: DispatchNetwork) -> Dictionary:
	match segment.kind:
		SignalSchedule.Kind.REPORT: return SupervisorVoice.record(report(id, segment, network), SupervisorVoice.ident(SurveyMonitor.PITCH))
		SignalSchedule.Kind.MORSE: return {"clip": Morse.clip(SignalBulletins.morse(_seed, id, rules())), "lines": [], "caption": ""}
		SignalSchedule.Kind.FAULT: return SupervisorVoice.record(SignalBulletins.fault(_seed, id, rules()))
	return SupervisorVoice.record(_message(id))


## A station reads its demand, and at times a giant near it, once per turn.
func report(id: String, segment: SignalSchedule.Segment, network: DispatchNetwork) -> PackedStringArray:
	if _reports.get(id, {}).get("start") != segment.start:
		var lines := SupervisorVoice.station_report(network, id)
		var point: Vector2 = network.station(id).point
		var giants := network.giants(point, SignalSurvey.BROADCAST_RANGE)
		if not giants.is_empty() and SignalSchedule.random_for(_seed, id, "giant:%d" % segment.index).randf() < rules().giant_chance:
			lines.insert(lines.size() - 1, SupervisorVoice.lost_giant(giants[0], point))
		_reports[id] = {"start": segment.start, "lines": lines}
	return _reports[id].lines
