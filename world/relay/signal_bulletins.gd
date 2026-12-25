extends RefCounted
class_name SignalBulletins
## What each ordinary signal has to say. The words belong to the war and name no real place, except in
## clues. Clues and the two guaranteed signals look up real sites, which is slow, so the receiver reads
## this on its worker thread.

enum Topic { ORDER, PAST, RULE, CLUE, ROSTER }
const PITCH := 0.8 ## Playback speed of the old machines, slower than the stations and the supervisor.
## Call letters that no relay station has.
const NO_STATION := [&"india", &"oscar"]
const PLAYER_LETTER := &"kilo"

var field: WorldField
var rules: SignalProfile
var _known: Dictionary[String, Dictionary] = {}
var _chosen := false
var rule_signal := ""
var roster_signal := ""


func _init(world: WorldField, profile: SignalProfile) -> void:
	field = world
	rules = profile


## {programme} for one signal, with {topic, lines} when it reads a message and `target`, the place's id, for a clue.
func of(id: String, point: Vector2) -> Dictionary:
	if not _known.has(id): _known[id] = _write(id, point)
	return _known[id]


func _write(id: String, point: Vector2) -> Dictionary:
	_choose()
	if id == roster_signal: return {"programme": SignalSchedule.Kind.MESSAGE, "topic": Topic.ROSTER, "lines": roster(DispatchNetwork.unit)}
	if id == rule_signal: return {"programme": SignalSchedule.Kind.MESSAGE, "topic": Topic.RULE, "lines": rule(field.world_seed, id, rules)}
	var programme := SignalSchedule.programme_of(field.world_seed, id, rules)
	if programme not in [SignalSchedule.Kind.MUSIC, SignalSchedule.Kind.MESSAGE]: return {"programme": programme}
	var roll := SignalSchedule.random_for(field.world_seed, id, "topic").randf()
	if roll < rules.rule_share: return {"programme": programme, "topic": Topic.RULE, "lines": rule(field.world_seed, id, rules)}
	if roll < rules.rule_share + rules.clue_share:
		var place := _place(id, point)
		if not place.is_empty(): return {"programme": programme, "topic": Topic.CLUE, "lines": clue(point, place), "target": place.id}
	var order := roll < (1.0 + rules.rule_share + rules.clue_share) * 0.5
	return {"programme": programme, "topic": Topic.ORDER if order else Topic.PAST, "lines": wartime(field.world_seed, id, rules, order)}


## One signal near the opening always reads a rule, and one signal in the world the roster.
func _choose() -> void:
	if _chosen: return
	_chosen = true
	rule_signal = _pick("rule", rules.rule_radius)
	roster_signal = _pick("roster", rules.roster_radius)


func _pick(domain: String, radius: float) -> String:
	var opening := RelayDirectory.opening_point(field)
	var random := SignalSchedule.random_for(field.world_seed, "world", domain)
	for key in _regions(opening, radius, random):
		var ids := PackedStringArray()
		for site in field.locations.plan(key):
			if carries(site) and at(site).distance_to(opening) <= radius and site.id != rule_signal: ids.append(site.id)
		if not ids.is_empty(): return ids[random.randi_range(0, ids.size() - 1)]
	return ""


## Regions around a point in a seeded order.
func _regions(point: Vector2, radius: float, random: RandomNumberGenerator) -> Array[Vector2i]:
	var a := field.regions.at(point - Vector2.ONE * radius)
	var b := field.regions.at(point + Vector2.ONE * radius)
	var result: Array[Vector2i] = []
	for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1): result.insert(random.randi_range(0, result.size()), Vector2i(x, y))
	return result


## Whether a site is an ordinary signal: neither a shelter the run starts in nor a relay station.
static func carries(site: SitePlan) -> bool:
	return site.access != PoiDefinition.Access.FIXED and RelayDirectory.region_key(site.id) == null


static func at(site: SitePlan) -> Vector2:
	return Vector2(site.building.origin.x, site.building.origin.z)


## A shelter or an abandoned relay station within reach of the signal: {id, point, name}.
func _place(id: String, point: Vector2) -> Dictionary:
	var random := SignalSchedule.random_for(field.world_seed, id, "clue")
	var relays: Array[Dictionary] = []
	for station in RelayDirectory.stations(field, point, rules.clue_reach.y):
		if station.point.distance_to(point) >= rules.clue_reach.x and field.relay_abandoned(station.id): relays.append(station)
	var relay := {}
	if not relays.is_empty():
		var station := relays[random.randi_range(0, relays.size() - 1)]
		relay = {"id": station.id, "point": station.point, "name": "relay station " + SupervisorVoice.code(RelayDirectory.code(station.id, field.profile))}
		if random.randf() < 0.5: return relay
	for key in _regions(point, rules.clue_reach.y, random).slice(0, 12):
		for site in field.locations.plan(key):
			var distance := at(site).distance_to(point)
			if site.definition.survey_name != "SHELTER" or site.id == id or distance < rules.clue_reach.x or distance > rules.clue_reach.y: continue
			return {"id": site.id, "point": at(site), "name": "shelter " + shelter_code(field.world_seed, site.id)}
	return relay


## The number a shelter goes by in every clue.
static func shelter_code(world_seed: int, id: String) -> String:
	return " ".join(fill("{letter} {digit} {digit}", SignalSchedule.random_for(world_seed, id, "shelter")))


static func clue(from: Vector2, place: Dictionary) -> PackedStringArray:
	return PackedStringArray(["survey record . %s . abandoned . %s . end of message ." % [place.name, SupervisorVoice.heading(from, place.point)]])


## Every unit before this one. The numbers start over after 99.
static func roster(unit: int) -> PackedStringArray:
	var lines := PackedStringArray()
	for number in range(1, SupervisorVoice.previous_unit(unit) + 1): lines.append("unit kilo %s . status lost ." % SupervisorVoice.digits(number))
	return lines


static func rule(world_seed: int, id: String, profile: SignalProfile) -> PackedStringArray:
	return _draw(world_seed, id, profile.survival_rules)


static func wartime(world_seed: int, id: String, profile: SignalProfile, order: bool) -> PackedStringArray:
	return _draw(world_seed, id, profile.orders if order else profile.past)


## A machine stuck on the first sentence of an order.
static func fault(world_seed: int, id: String, profile: SignalProfile) -> PackedStringArray:
	var sentence := wartime(world_seed, id, profile, true)[0].get_slice(" . ", 0) + " ."
	var lines := PackedStringArray()
	lines.resize(SignalSchedule.random_for(world_seed, id, "fault").randi_range(profile.fault_repeats.x, profile.fault_repeats.y))
	lines.fill(sentence)
	return lines


static func morse(world_seed: int, id: String, profile: SignalProfile) -> String:
	return profile.morse[SignalSchedule.random_for(world_seed, id, "morse").randi_range(0, profile.morse.size() - 1)]


static func _draw(world_seed: int, id: String, templates: PackedStringArray) -> PackedStringArray:
	var random := SignalSchedule.random_for(world_seed, id, "words")
	return PackedStringArray([" ".join(fill(templates[random.randi_range(0, templates.size() - 1)], random))])


## Fills a template's slots. Names neither the player's unit nor a real station.
static func fill(template: String, random: RandomNumberGenerator) -> PackedStringArray:
	var pick := func(options: Array) -> String: return options[random.randi_range(0, options.size() - 1)]
	var letters := WordBank.LETTERS.filter(func(letter: StringName) -> bool: return letter != PLAYER_LETTER)
	var out := PackedStringArray()
	for token in WordBank.tokenize(template):
		match token:
			"{unit}": out.append_array([pick.call(letters), pick.call(WordBank.DIGITS), pick.call(WordBank.DIGITS)])
			"{station}": out.append_array([pick.call(NO_STATION), pick.call(WordBank.DIGITS)])
			"{letter}": out.append(pick.call(letters))
			"{digit}": out.append(pick.call(WordBank.DIGITS))
			_: out.append(pick.call(Array(token.trim_prefix("{").trim_suffix("}").split("|"))) if token.begins_with("{") else token)
	return out


## Seconds the lines take on the air.
static func duration(lines: PackedStringArray) -> float:
	var length := 0.0
	for line in lines: length += SupervisorVoice.BANK.duration(WordBank.tokenize(line), SupervisorVoice.WORD_GAP, SupervisorVoice.STOP_GAP)
	return length / PITCH
