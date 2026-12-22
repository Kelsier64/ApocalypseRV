extends Timer
class_name BroadcastSchedule
## The receiver decides whether a due transmission is audible.
## A draw is either a fixed clip or a template the dispatch computer reads from its word bank.
const OPERATORS := [
	preload("res://assets/audio/actions/reply.wav"),
	preload("res://assets/audio/actions/lights.wav"),
]
const OPERATOR_LINES := ["Hello? Can you hear me? Please, say something.", "I switched the lights off. They're still on."]
enum Insert { REPLY, LIGHTS, ANOMALOUS, FOG, NIGHT }
const ADVISORIES := {
	Insert.ANOMALOUS: "attention unit zero zero zero . status nominal . status lost . status nominal .",
	Insert.FOG: "advisory . fog ahead . remain on route . end of message .",
	Insert.NIGHT: "all units . do not leave the road in the dark . end of message .",
}
const FIRST_SIGNAL_DELAY := Vector2(3.0, 7.0)
const SIGNAL_GAP := Vector2(18.0, 42.0)

@export var transmissions: Array[AudioStream] = []
## Token lines with slots: {unit} call letter and two digits, {letter}, {digit}, {a|b} one of the words.
## {station} and {status} read one station from the supervisor's list; without a list the line is skipped.
@export var templates: PackedStringArray = []
@export var voice: WordBank
@export var word_gap: float
@export var stop_gap: float
var rng := RandomNumberGenerator.new()
## DispatchNetwork.list rows the templates may name.
var stations: Array[Dictionary] = []
## Caption of the last draw; empty for a clip without words.
var caption := ""
var _last := -1
var _last_insert := -1

func start_first() -> void:
	if _count() > 0:
		start(rng.randf_range(FIRST_SIGNAL_DELAY.x, FIRST_SIGNAL_DELAY.y))

func start_next() -> void:
	if _count() > 0:
		start(rng.randf_range(SIGNAL_GAP.x, SIGNAL_GAP.y))

func _count() -> int:
	return transmissions.size() + (templates.size() if voice else 0)

func draw() -> AudioStream:
	var count := _count()
	caption = ""
	if count == 0: return null
	var network := DispatchNetwork.find(self) if is_inside_tree() else null
	if network != null: stations = network.list
	# Space out interruptions. A single forced template stays deterministic for auditions.
	if is_inside_tree() and voice and templates.size() > 1:
		var world := get_tree().current_scene
		var clock := world.get_node_or_null("WorldClock") as WorldClock if world else null
		if clock != null:
			var weather := clock.effective_visual_weather()
			var insert := choose_insert(rng.randf(), weather.z, clock.daylight())
			if insert != -1 and _last_insert == -1:
				_last_insert = insert
				return play_insert(insert)
			_last_insert = -1
	var choices := _drawable()
	if choices.size() > 1: choices.erase(_last)
	if choices.is_empty(): return null
	var index := choices[rng.randi_range(0, choices.size() - 1)]
	_last = index
	if index < transmissions.size(): return transmissions[index]
	return speak(fill(templates[index - transmissions.size()]))

func _drawable() -> Array[int]:
	var out: Array[int] = []
	for index in _count():
		var spoken := index - transmissions.size()
		if spoken < 0 or not stations.is_empty() or not "{station}" in templates[spoken]: out.append(index)
	return out

static func choose_insert(roll: float, fog: float, daylight: float) -> int:
	if roll < .02: return Insert.ANOMALOUS
	if roll < .06: return Insert.REPLY
	if roll < .10: return Insert.LIGHTS
	if roll < .32 and fog >= .5: return Insert.FOG
	if roll < .32 and daylight < .2: return Insert.NIGHT
	return -1

func play_insert(kind: int) -> AudioStream:
	if ADVISORIES.has(kind): return speak(WordBank.tokenize(ADVISORIES[kind]))
	caption = OPERATOR_LINES[kind]
	return OPERATORS[kind]

## Fills a template's slots from this schedule's own generator, never the gameplay one.
func fill(template: String) -> PackedStringArray:
	var out := PackedStringArray()
	var station: Dictionary = stations[rng.randi_range(0, stations.size() - 1)] if not stations.is_empty() and "{station}" in template else {}
	for token in WordBank.tokenize(template):
		if not token.begins_with("{"):
			out.append(token)
			continue
		var slot := token.trim_prefix("{").trim_suffix("}")
		match slot:
			"unit": out.append_array([_pick(WordBank.LETTERS), _pick(WordBank.DIGITS), _pick(WordBank.DIGITS)])
			"letter": out.append(_pick(WordBank.LETTERS))
			"digit": out.append(_pick(WordBank.DIGITS))
			"station": if not station.is_empty(): out.append_array(WordBank.tokenize(SupervisorVoice.code(station.code)))
			"status": if not station.is_empty(): out.append("offline" if station.power else "nominal")
			_: out.append(_pick(slot.split("|")))
	return out

func speak(tokens: PackedStringArray) -> AudioStream:
	caption = WordBank.caption(tokens)
	return voice.compose(tokens, word_gap, stop_gap)

func _pick(options: Variant) -> String:
	return String(options[rng.randi_range(0, options.size() - 1)])
