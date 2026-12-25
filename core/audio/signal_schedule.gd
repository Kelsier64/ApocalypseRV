extends RefCounted
class_name SignalSchedule
## When one signal plays what. Follows only from the world seed, the signal's id and the time,
## never from the kind of place it comes from. Every turn on the air is followed by a gap.

enum Kind { GAP, CARRIER, SHOW, MUSIC, MESSAGE, MORSE, FAULT, REPORT }
const VERSION := 1

class Segment:
	var kind: Kind
	var index: int ## Even while something is on, odd in the gap after it.
	var start: float
	var ends: float
	var song := -1

	func speaks() -> bool:
		return kind >= Kind.MESSAGE

var programme: Kind
var long_gaps := false ## The roster rests as long as a song.
var _seed: int
var _id: String
var _rules: SignalProfile
var _length: float ## Seconds of the signal's own message, morse or report slot.
var _epoch: float
var _turned := 0 ## First turn of the programme after `begin`.
var _direct := false ## The first turn runs straight into the second.
var _at := 0 ## Segment the last lookup ended on, and its start.
var _from: float


static func random_for(world_seed: int, id: String, domain: String) -> RandomNumberGenerator:
	return SitePlan.random_for(world_seed, id, "signal_" + domain, VERSION)


## The programme an ordinary signal carries.
static func programme_of(world_seed: int, id: String, rules: SignalProfile) -> Kind:
	var roll := random_for(world_seed, id, "programme").randf()
	for entry: Array in [[Kind.MUSIC, rules.music_share], [Kind.MESSAGE, rules.message_share],
			[Kind.SHOW, rules.show_share], [Kind.MORSE, rules.morse_share], [Kind.FAULT, rules.fault_share]]:
		roll -= entry[1]
		if roll < 0.0: return entry[0]
	return Kind.CARRIER


func _init(world_seed: int, id: String, carried: Kind, rules: SignalProfile, length: float) -> void:
	_seed = world_seed
	_id = id
	programme = carried
	_rules = rules
	_length = length
	begin(-random_for(world_seed, id, "stagger").randf() * rules.stagger)


## Starts the programme over at `time`, from its nth turn. `direct` leaves out the first gap.
func begin(time: float, turn := 0, direct := false) -> void:
	_epoch = time
	_turned = turn
	_direct = direct
	_at = 0
	_from = time


## What is on at `time`, which must not lie before the programme began.
func at(time: float) -> Segment:
	if time < _from:
		_at = 0
		_from = _epoch
	var segment := _segment(_at, _from)
	while time >= segment.ends:
		_at += 1
		_from = segment.ends
		segment = _segment(_at, _from)
	return segment


func _segment(index: int, start: float) -> Segment:
	var result := Segment.new()
	result.index = index
	result.start = start
	result.ends = INF
	var turn := index / 2
	var kind := _kind(turn)
	if index % 2 == 0:
		result.kind = kind
		if kind == Kind.MUSIC: result.song = _song(turn)
		if kind not in [Kind.CARRIER, Kind.SHOW]: result.ends = start + _duration(kind, result.song)
	else:
		result.kind = Kind.GAP
		var span := _rules.gap_after(Kind.MUSIC if long_gaps else kind)
		var length := random_for(_seed, _id, "gap:%d" % turn).randf_range(span.x, span.y)
		result.ends = start + (0.0 if _direct and turn == 0 else length)
	return result


## Songs always take turns with words, so two never follow each other.
func _kind(turn: int) -> Kind:
	var second := (turn + _turned) % 2 == 1
	match programme:
		Kind.MUSIC: return Kind.MUSIC if second else Kind.MESSAGE
		Kind.REPORT: return Kind.MUSIC if second else Kind.REPORT
	return programme


## Goes through the whole list in the signal's own order before a song returns.
func _song(turn: int) -> int:
	var count := _rules.songs.size()
	if count == 0: return -1
	var first := random_for(_seed, _id, "song").randi_range(0, count - 1)
	return (first + (turn + _turned) / 2) % count


func _duration(kind: Kind, song: int) -> float:
	if kind != Kind.MUSIC: return _length
	return _rules.songs[song].get_length() if song >= 0 else 0.0
