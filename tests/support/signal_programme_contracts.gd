extends RefCounted
## The bands: when each signal plays what, and that what it says holds in the world.
const Kind := SignalSchedule.Kind
const Topic := SignalBulletins.Topic
const HOUR := 3600.0


static func verify(check: Callable) -> void:
	_schedule(check)
	_words(check)
	for world_seed in [42, 913]: _world(world_seed, check)


static func _with_songs() -> SignalProfile:
	var rules: SignalProfile = SignalProgrammes.rules().duplicate()
	var songs: Array[AudioStream] = []
	for seconds in [90, 140, 60]:
		var song := AudioStreamWAV.new()
		var silence := PackedByteArray()
		song.mix_rate = 1000
		silence.resize(seconds * song.mix_rate)
		song.data = silence
		songs.append(song)
	rules.songs = songs
	return rules


static func _schedule(check: Callable) -> void:
	var rules := _with_songs()
	var starts := {}
	for i in 12:
		var programme: Kind = [Kind.MUSIC, Kind.REPORT, Kind.MESSAGE][i % 3]
		var schedule := SignalSchedule.new(42, "signal%d" % i, programme, rules, 20.0)
		var again := SignalSchedule.new(42, "signal%d" % i, programme, rules, 20.0)
		var times := range(0, int(6 * HOUR), 47)
		var forward := times.map(func(time: int) -> Array: return _reading(schedule.at(time)))
		times.reverse()
		var backward := times.map(func(time: int) -> Array: return _reading(again.at(time)))
		backward.reverse()
		check.call(forward == backward, "The same seed and time give the same segment, in whatever order they are asked for")
		starts[schedule.at(0.0).ends] = true
		var time := 0.0
		var before := Kind.GAP
		var spoken := Kind.GAP
		var song := -1
		for step in 60:
			var segment := schedule.at(time)
			check.call(segment.start <= time and segment.ends > time, "A segment covers the time it was asked for")
			if step > 0:
				check.call((segment.kind == Kind.GAP) != (before == Kind.GAP), "Every segment is followed by a gap")
				if segment.kind == Kind.GAP and step > 1:
					var span := rules.gap_after(before)
					check.call(segment.ends - segment.start >= span.x and segment.ends - segment.start <= span.y, "Gaps keep to the profile")
			if segment.kind != Kind.GAP:
				check.call(segment.kind != Kind.MUSIC or spoken != Kind.MUSIC, "Two songs never follow each other")
				if segment.kind == Kind.MUSIC:
					check.call(segment.song != song, "A song does not come round again at once")
					song = segment.song
				spoken = segment.kind
			before = segment.kind
			time = segment.ends
	check.call(starts.size() == 12, "Signals are out of step with each other")
	var silent := SignalSchedule.new(42, "signal", Kind.MUSIC, SignalProgrammes.rules(), 20.0)
	check.call(SignalProgrammes.rules().songs.is_empty(), "Songs exist: play them in SurveyMonitor and drop this check")
	for time in range(0, int(6 * HOUR), 47): check.call(silent.at(time).kind != Kind.MUSIC, "Without songs their turn is silence")
	check.call(SignalSchedule.new(42, "signal", Kind.SHOW, rules, 0.0).at(HOUR).ends == INF, "A show without content only has a carrier")
	var programmes := SignalProgrammes.new(42)
	programmes.publish([{"id": "roster", "bulletin": {"programme": Kind.MESSAGE, "topic": Topic.ROSTER, "lines": SignalBulletins.roster(5)}}])
	while programmes.now("roster", null).kind != Kind.GAP: programmes.clock += 1.0
	var rest := programmes.now("roster", null)
	check.call(rest.ends - rest.start >= rules.song_gap.x, "The roster stays quiet for a long time before it starts over")
	var opened := SignalSchedule.new(42, "signal", Kind.REPORT, rules, 20.0)
	opened.begin(500.0, 0, true)
	check.call(opened.at(500.0).kind == Kind.REPORT and opened.at(opened.at(500.0).ends).kind == Kind.MUSIC, "A station signing on reads its report, then plays a song")
	var count := {}
	var total := 3000
	for i in total:
		var kind := SignalSchedule.programme_of(42, "site%d" % i, rules)
		count[kind] = count.get(kind, 0) + 1
	for entry: Array in [[Kind.MUSIC, rules.music_share], [Kind.MESSAGE, rules.message_share], [Kind.SHOW, rules.show_share]]:
		check.call(absf(float(count[entry[0]]) / total - entry[1]) < 0.04, "%s keeps its share of the signals" % Kind.keys()[entry[0]])


static func _reading(segment: SignalSchedule.Segment) -> Array:
	return [segment.kind, segment.index, segment.start, segment.ends, segment.song]


static func _words(check: Callable) -> void:
	var rules := SignalProgrammes.rules()
	var bank := SupervisorVoice.BANK
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for template in rules.orders + rules.past + rules.survival_rules:
		for draw in 20:
			var tokens := SignalBulletins.fill(template, random)
			check.call(bank.missing(tokens).is_empty(), "Every word is banked: %s" % " ".join(tokens))
			check.call(not String(SignalBulletins.PLAYER_LETTER) in tokens, "The bands never address the player's unit")
	for letter: StringName in SignalBulletins.NO_STATION:
		check.call(letter in WordBank.LETTERS and not letter.substr(0, 1).to_upper() in RelayDirectory.LETTERS, "Orders name no real station")
	var fault := SignalBulletins.fault(42, "signal", rules)
	check.call(fault.size() >= rules.fault_repeats.x and fault[0] == fault[-1], "A faulty machine repeats one sentence")
	check.call(absf(SignalBulletins.duration(fault) * SignalBulletins.PITCH - SupervisorVoice.record(fault).clip.get_length()) < 0.05, "The schedule knows how long a message takes")
	for text in rules.morse: check.call(absf(Morse.duration(text) - Morse.clip(text).get_length()) < 0.01, "The schedule knows how long morse takes")
	check.call(Morse.keyed("SOS E") == PackedInt32Array([1, -1, 1, -1, 1, -3, 3, -1, 3, -1, 3, -3, 1, -1, 1, -1, 1, -7, 1, -3]), "Morse keeps its spacing")
	var roster := SignalBulletins.roster(DispatchNetwork.unit)
	check.call(roster.size() == DispatchNetwork.unit - 1 and SupervisorVoice.digits(DispatchNetwork.unit - 1) in roster[-1], "The roster ends with the unit before the player's")
	check.call(SignalBulletins.roster(1).size() == 99, "After the numbers start over the roster holds them all")
	check.call(bank.missing(WordBank.tokenize(" ".join(SignalBulletins.roster(1)))).is_empty(), "The roster is banked")
	print("ROSTER seconds=%.0f" % SignalBulletins.duration(roster))
	var longest := 0.0
	for item: String in SupervisorVoice.SPOKEN:
		var report := PackedStringArray(["relay station november seven . online .", "demand . " + SupervisorVoice.demand(item, 3),
			"warning unit november seven . status lost . one point four kilometers northwest .", "end of message ."])
		longest = maxf(longest, SupervisorVoice.record(report, SupervisorVoice.ident(SurveyMonitor.PITCH)).clip.get_length() / SurveyMonitor.PITCH)
	check.call(longest < rules.report_slot, "The longest report fits its slot (%.1f s)" % longest)
	var here := Vector2(500, -200)
	check.call(SupervisorVoice.heading(here, here + Vector2(3100, 0)) == "three kilometers east", "Distances are spoken in kilometers")
	check.call(SupervisorVoice.heading(here, here + Vector2(0, -1200)) == "one point two kilometers north", "A near place gets a tenth")


static func _world(world_seed: int, check: Callable) -> void:
	var field := WorldField.new(world_seed)
	var rules := SignalProgrammes.rules()
	var bulletins := SignalBulletins.new(field, rules)
	var opening := RelayDirectory.opening_point(field)
	bulletins._choose()
	for entry: Array in [[bulletins.rule_signal, rules.rule_radius, Topic.RULE], [bulletins.roster_signal, rules.roster_radius, Topic.ROSTER]]:
		var place := _site(field, entry[0])
		check.call(place != null and SignalBulletins.at(place).distance_to(opening) <= entry[1], "A guaranteed signal stands within reach of the opening")
		if place == null: continue
		var bulletin := bulletins.of(place.id, SignalBulletins.at(place))
		check.call(bulletin.topic == entry[2] and bulletin.programme == Kind.MESSAGE, "A guaranteed signal reads its message")
	var again := SignalBulletins.new(WorldField.new(world_seed), rules)
	again._choose()
	check.call(again.rule_signal == bulletins.rule_signal and again.roster_signal == bulletins.roster_signal, "The seed fixes the guaranteed signals")
	var clues := 0
	var messages := 0
	for x in range(-3, 4):
		for y in range(-3, 4):
			for site in field.locations.plan(Vector2i(x, y)):
				if not SignalBulletins.carries(site): continue
				var from := SignalBulletins.at(site)
				var bulletin := bulletins.of(site.id, from)
				if site.id in [bulletins.rule_signal, bulletins.roster_signal]: continue
				check.call(bulletin.programme == SignalSchedule.programme_of(world_seed, site.id, rules), "The kind of place does not change the draw")
				check.call(bulletin.get("topic") != Topic.ROSTER, "Only one signal reads the roster")
				if bulletin.has("lines"): messages += 1
				if bulletin.get("topic") != Topic.CLUE: continue
				clues += 1
				_clue(field, bulletin, site.id, from, check)
	check.call(clues > 0 and clues < messages * 0.3, "A few signals hold a clue (%d of %d)" % [clues, messages])


static func _clue(field: WorldField, bulletin: Dictionary, id: String, from: Vector2, check: Callable) -> void:
	check.call(bulletin.target != id, "A clue never names the place it comes from")
	var relay := RelayDirectory.station(field, bulletin.target)
	var point: Vector2
	if not relay.is_empty():
		check.call(field.relay_abandoned(bulletin.target), "A clue names only abandoned stations")
		point = relay.point
	else:
		var site := _site(field, bulletin.target)
		check.call(site != null and site.definition.survey_name == "SHELTER", "A clue leads to a real shelter")
		if site == null: return
		point = SignalBulletins.at(site)
	check.call(SupervisorVoice.heading(from, point) in bulletin.lines[0] and bulletin.lines[0].begins_with("survey record"), "A clue gives the way from where it is sent")
	check.call(SupervisorVoice.BANK.missing(WordBank.tokenize(bulletin.lines[0])).is_empty(), "A clue is banked")


static func _site(field: WorldField, id: String) -> SitePlan:
	var key := id.split(":")[1].split(",") if id.begins_with("region:") else PackedStringArray()
	if key.size() != 2: return null
	for site in field.locations.plan(Vector2i(key[0].to_int(), key[1].to_int())):
		if site.id == id: return site
	return null
