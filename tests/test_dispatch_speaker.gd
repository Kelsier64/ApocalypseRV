extends SceneTree

const CAPTION_LAYOUT := preload("res://tests/support/broadcast_caption_layout.gd")

class TestCoverage extends DispatchNetwork:
	var strength := 1.0
	var sampled_point := Vector3.INF

	func signal_at(point: Vector3) -> float:
		sampled_point = point
		return strength

## Stands in for a Slender Speaker, which the network only knows by its group, place and serial.
class Giant extends Node3D:
	var serial := 0

	static func at(point: Vector3, number: int) -> Giant:
		var giant := Giant.new()
		giant.position = point
		giant.serial = number
		giant.add_to_group("slender_speaker")
		return giant

var failures: Array[String] = []
var world := Node3D.new()
var coverage := TestCoverage.new()

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func run() -> void:
	check_coverage()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	check_word_bank()
	check_hud_link()
	check_station_giants()
	await check_captions()
	var recipe := RecipeCatalog.find("dispatch_speaker")
	check(recipe != null and recipe.scene_path == DispatchSpeaker.SCENE, "Fabricator produces the registered speaker")
	check(SaveSceneCatalog.resolve(DispatchSpeaker.SCENE, "item") != null, "Checkpoint catalog accepts speaker")
	for shell_scene: PackedScene in [preload("res://rv/starter_rv.tscn"), preload("res://rv/new_rv.tscn")]:
		var shell := shell_scene.instantiate()
		world.add_child(shell)
		var rv := shell.get_node("Chassis") as Chassis
		rv.freeze = true
		rv.set_physics_process(false)
		await process_frame
		await physics_frame
		var speaker := rv.get_node("DispatchSpeaker") as DispatchSpeaker
		var count := rv.get_equipment().filter(func(device): return device is DispatchSpeaker).size()
		check(count == 1 and speaker.mount_support == rv.get_node("RoofFront"), "Both RV presets hang one receiver from the front roof")
		var to_driver: Vector3 = rv.get_node("DriverSeat/Camera3D").global_position - speaker.global_position
		check(speaker.global_basis.z.dot(to_driver.normalized()) > 0.9, "The preinstalled receiver faces the driver")
		check_screen(rv)
		if shell_scene.resource_path.ends_with("new_rv.tscn"):
			check_device(rv, speaker)
			check_inserts(rv, speaker)
			await check_caption_sources(speaker)
			rv.get_node("RoofFront").take_damage(rv.get_node("RoofFront").max_health)
			await process_frame
			check(not speaker.powered and not speaker.speaker.playing and not speaker.is_fixed, "Destroying the supporting roof drops and silences the receiver")
		else:
			speaker.step_work(0.1)
			speaker.receive()
			speaker.take_damage(speaker.max_health)
			check(not speaker.powered and not speaker.speaker.playing and not speaker.replying, "Zero health interrupts playback")
			speaker.key_handset()
			check(not speaker.replying, "A broken handset cannot answer")
		shell.queue_free()
		await process_frame
	world.queue_free()
	coverage.free()
	await process_frame
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS: dispatch speaker coverage, power, mounting, controls, word bank voice, captions and removal")
	quit(0 if failures.is_empty() else 1)

func check_screen(rv: Chassis) -> void:
	var screen := rv.get_node("DispatchScreen") as DispatchScreen
	check(screen.is_fixed and screen.mount_support == rv.get_node("LeftRear"), "Both RV presets carry a dispatch screen on the left window post")
	screen.step_work(0.1)
	check(screen.powered, "RV power lights the dispatch screen")
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.dispatch = RelayDispatch.new(7, Vector2.ZERO, DispatchNetwork.rules(), RelayDirectory.known_recipes(), "")
	var station := {"id": "region:0,0:slot:relay", "point": Vector2(0, -900), "frequency": 10437}
	for row in network.dispatch.board([station] as Array[Dictionary], Vector2.ZERO): network.list.append(row.merged({"code": "K7", "frequency": station.frequency}))
	world.add_child(network)
	network.set_process(false)
	screen.advance(1.0)
	check(screen.page.rows == [["K7", "N", "104.3"]], "The tube lists each station's code, bearing and coarse frequency, never its demand")
	var entry: Dictionary = screen.ui.entries()[0]
	check(entry.needs.size() == 1 and entry.needs[0][1] == network.list[0].count, "The full page lists what the station asks for")
	check(SupervisorVoice.BANK.missing(WordBank.tokenize(" ".join(SupervisorVoice.board(network)))).is_empty(), "The supervisor can read the whole list")
	check(screen.aims_at_key(screen.get_node("Model/RepeatButton").global_position) and not screen.aims_at_key(screen.global_position), "Only the key repeats the message")
	var fabricator := rv.get_node_or_null("CraftingStation") as CraftingStation
	if fabricator != null:
		var locked := network.dispatch.profile.unlocks[0]
		check(fabricator.craft_rejection_reason(locked) == "Not authorized" and fabricator.queue_recipe(locked).is_empty(), "The crafting station refuses a locked recipe")
		check(fabricator.craft_rejection_reason("battery") != "Not authorized", "Ordinary recipes need no authorization")
		for i in network.dispatch.profile.unlock_every: network.dispatch.quota.completed["region:%d,9:slot:relay" % i] = true
		check(fabricator.craft_rejection_reason(locked) != "Not authorized", "Supplying enough stations opens the recipe")
		network.dispatch.quota.completed.clear()
	screen.network = null
	screen.set_enabled(false)
	check(not screen.powered, "Switching the screen off clears the tube")
	screen.set_enabled(true)
	network.free()

## Coverage follows the stations on the air, and the line follows coverage.
func check_coverage() -> void:
	var network := DispatchNetwork.new()
	var rules := DispatchNetwork.rules()
	check(network.coverage_gap(Vector3.ZERO) == INF and network.signal_at(Vector3.ZERO) == 1.0, "Before the first survey nothing is covered and the line is clear")
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, rules, RelayDirectory.known_recipes(), "")
	var spacing := rules.coverage_radius * 4.0
	for i in range(1, 9): network._stations.append({"id": "region:%d,0:slot:relay" % i, "point": Vector2(i * spacing, 0), "frequency": 10437})
	network._map_coverage()
	check(is_equal_approx(network.coverage_gap(Vector3.ZERO), -rules.coverage_radius), "The opening shelter is covered")
	var dead := {}
	var live := false
	for station in network._stations:
		var covered := network.coverage_gap(Vector3(station.point.x, 80.0, station.point.y)) < 0.0
		check(covered == network.broadcasting(station.id), "Only stations on the air cover their surroundings")
		live = live or covered
		if not covered: dead = station
	check(live and not dead.is_empty(), "The fixture holds live and dead stations")
	network.dispatch.quota.repaired[dead.id] = true
	network._map_coverage()
	check(network.coverage_gap(Vector3(dead.point.x, 0, dead.point.y)) < 0.0, "A repair covers the station's surroundings")
	var at := func(gap: float) -> float: return network.signal_at(Vector3(0, 0, rules.coverage_radius + gap))
	check(at.call(-rules.coverage_fade.x) == 1.0 and at.call(rules.coverage_fade.y) == 0.0, "The line is clear well inside and at its worst far outside")
	check(at.call(-rules.coverage_fade.x * 0.5) > at.call(0.0) and at.call(0.0) > at.call(rules.coverage_fade.y * 0.5), "The meter falls before the edge and keeps falling beyond it")
	network._rules = rules.duplicate()
	network._rules.coverage_radius = 0.0
	network._map_coverage()
	check(network.coverage_gap(Vector3.ZERO) == INF and network.signal_at(Vector3(0, 0, spacing)) == 1.0, "Without a radius the rule is off")
	DispatchNetwork._rules = rules
	network.free()

## The HUD's carrier: clear without a network or a survey, lost at the edge, regained a margin inside.
func check_hud_link() -> void:
	var rules := DispatchNetwork.rules()
	var player := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	world.add_child(player)
	player.set_physics_process(false)
	var hud = player.health_bar
	var read := func(node: Node3D, gap: float) -> bool:
		node.global_position = Vector3(0, 0, rules.coverage_radius + gap)
		hud._process(hud.LINK_SAMPLE)
		return hud.linked
	check(rules.link_margin > 0.0 and rules.link_margin < rules.coverage_radius, "The regain margin lies inside coverage")
	check(DispatchNetwork.find(player) == null and read.call(player, rules.coverage_fade.y), "Without a network the HUD keeps its link")
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	world.add_child(network)
	check(read.call(player, rules.coverage_fade.y) and hud.link_text() == "LINK OK", "Before the first survey the HUD keeps its link")
	network.coverage.append(Vector2.ZERO)
	check(read.call(player, -rules.coverage_radius), "The link holds at a station")
	check(read.call(player, -rules.link_margin * 0.5), "The link holds up to the edge")
	check(not read.call(player, rules.link_margin * 0.5) and hud.link_text() == "NO CARRIER", "Past the edge the carrier is gone")
	check(not read.call(player, -rules.link_margin * 0.5), "Stepping back over the edge does not flicker the link")
	check(read.call(player, -rules.link_margin * 1.5), "Well inside again the link returns")
	check(not read.call(player, rules.coverage_fade.y), "Far outside there is no carrier")
	var text := "Quota running. Deliver to any station."
	network.notice(text)
	check(hud.feed.lines.any(func(line): return line.source == "DSP" and line.text == text), "A notice arrives in full without a carrier")
	# An interior has its own coordinates; the link is judged where the player went in.
	var manager := PoiInstanceManager.new()
	world.add_child(manager)
	var room := SubViewport.new()
	room.own_world_3d = true
	manager.add_child(room)
	player.reparent(room)
	manager.stream_anchor = Vector3.ZERO
	check(read.call(player, rules.coverage_fade.y), "Inside a covered building the link holds at any interior position")
	manager.stream_anchor = Vector3(0, 0, rules.coverage_radius + rules.link_margin)
	check(not read.call(player, -rules.coverage_radius), "Inside a building beyond the edge there is no carrier")
	network.coverage.clear()
	check(read.call(player, 0.0), "With the rule off the link returns")
	manager.free()
	network.free()

## The supervisor's private line: alerts cut routine broadcasts, never each other or a reading.
func check_inserts(rv: Chassis, unit: DispatchSpeaker) -> void:
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	network._field = WorldField.new(42)
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, DispatchNetwork.rules(), RelayDirectory.known_recipes(), "")
	world.add_child(network)
	unit.network = null
	unit._sample()
	unit.speaker.stop()
	unit._finished()
	unit.receive()
	var routine := unit.speaker.stream
	network.dispatch.quota.phase_changed.connect(network._phase_changed)
	network.dispatch.quota.deadline = 0.0
	network.dispatch.quota.phase = DispatchQuota.Phase.ON_TIME
	network.dispatch.quota.update(1.0, Vector2.ZERO)
	check(unit.inserting and unit.speaking() and unit.speaker.stream != routine, "An overdue quota breaks into the routine broadcast")
	var alert := unit.speaker.stream as AudioStreamWAV
	var lead: PackedByteArray = SupervisorVoice.ALERT.data
	check(SupervisorVoice.ALERT.format == alert.format and SupervisorVoice.ALERT.mix_rate == alert.mix_rate and alert.data.slice(0, lead.size()) == lead, "An alert opens with the attention tone")
	unit.receive()
	check(unit.speaker.stream == alert and unit.key_handset() == "Line busy", "Nothing local cuts an alert short")
	unit.insert(SupervisorVoice.due(6))
	check(unit.speaker.stream == alert, "A second alert waits its turn")
	unit._finished()
	unit._process(0.0)
	check(unit.inserting and unit.speaker.stream != alert, "The waiting alert follows")
	unit._finished()
	check(not unit.inserting and not unit.schedule.is_stopped(), "Routine broadcasts resume after the alerts")
	var screen := rv.get_node("DispatchScreen") as DispatchScreen
	screen._voice.stream = SupervisorVoice.record(SupervisorVoice.due(6)).clip
	screen._voice.play()
	unit.insert(SupervisorVoice.due(6))
	check(not unit.inserting, "An alert lets the dispatch screen finish reading")
	screen._voice.stop()
	unit._process(0.0)
	check(unit.inserting, "The alert plays once the screen is quiet")
	unit._on_service_stopped()
	unit.insert(SupervisorVoice.due(6))
	check(not unit.inserting and not unit.speaking(), "A dead receiver drops alerts")
	unit.step_work(0.1)
	unit._sample()
	var spoken: Array = []
	network.announced.connect(func(lines: PackedStringArray, _urgent: bool) -> void: spoken.append(lines))
	var rows: Array[Dictionary] = []
	for item: String in SupervisorVoice.SPOKEN: rows.append({"id": item, "code": "K7", "bearing": rows.size() % 8, "power": item == "Battery", "item": item, "count": 2})
	network.list = rows.slice(0, 1)
	network._file_new()
	check(spoken.is_empty(), "The opening list is not announced")
	network.list = rows
	network._file_new()
	network._file_new()
	check(spoken.size() == 1 and spoken[0].size() == rows.size(), "Each new station is announced once")
	check(unit.inserting and _has_ident(unit.speaker.stream), "New demands open with the network ident, not the attention tone")
	var bank := SupervisorVoice.BANK
	var id := ""
	for i in 40:
		var candidate := "region:%d,0:slot:relay" % i
		network._stations.append({"id": candidate, "point": Vector2(i, 0), "frequency": 10437})
		if id.is_empty() and network.broadcasting(candidate): id = candidate
		check(network.broadcasting(candidate) != network.demand(candidate).needs_power(), "Only stations with power are on the air, whatever the list says")
	var report := SupervisorVoice.station_report(network, id)
	network.dispatch.quota.completed[id] = true
	var supplied := SupervisorVoice.station_report(network, id)
	check(report != supplied and network.broadcasting(id), "A supplied station stays on the air without a demand")
	for lines: PackedStringArray in [spoken[0], report, supplied, SupervisorVoice.due(6), SupervisorVoice.overdue(network)]:
		check(bank.missing(WordBank.tokenize(" ".join(lines))).is_empty(), "Every word is banked: %s" % " ".join(lines))
	network.free()
	unit.network = null

## A station's report at times adds a giant that really walks there.
func check_station_giants() -> void:
	var network := DispatchNetwork.new()
	network.set_process(false)
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, DispatchNetwork.rules(), RelayDirectory.known_recipes(), "")
	world.add_child(network)
	var id := ""
	for i in 40:
		id = "region:%d,0:slot:relay" % i
		network._stations.assign([{"id": id, "point": Vector2(400, -300), "frequency": 10437}])
		if network.broadcasting(id): break
	var programmes := SignalProgrammes.new(42)
	var reports := func() -> Array:
		var result := []
		for index in 200:
			var segment := SignalSchedule.Segment.new()
			segment.kind = SignalSchedule.Kind.REPORT
			segment.index = index
			segment.start = index
			result.append(" ".join(programmes.report(id, segment, network)))
		return result.filter(func(report: String) -> bool: return "status lost" in report)
	check(reports.call().is_empty(), "Without a giant no station reports one")
	var far := Giant.at(Vector3(400 + SignalSurvey.BROADCAST_RANGE + 50.0, 0, -300), 1)
	world.add_child(far)
	programmes = SignalProgrammes.new(42)
	check(reports.call().is_empty(), "A giant out of the station's range goes unreported")
	var giant := Giant.at(Vector3(400, 0, 1800), 2)
	world.add_child(giant)
	programmes = SignalProgrammes.new(42)
	var heard: Array = reports.call()
	check(absf(heard.size() / 200.0 - SignalProgrammes.rules().giant_chance) < 0.1, "Some of a station's reports add a giant (%d of 200)" % heard.size())
	var line := "warning unit %s . status lost . two kilometers south ." % SupervisorVoice.giant_unit(giant)
	check(heard.all(func(report: String) -> bool: return line in report), "The report gives the giant's number and its way from the station: %s" % heard[0])
	check(SupervisorVoice.BANK.missing(WordBank.tokenize(heard[0])).is_empty(), "The report is banked")
	check(SupervisorVoice.giant_unit(giant) != SupervisorVoice.giant_unit(far), "Two giants have their own numbers")
	far.free()
	giant.free()
	network.free()

func check_device(rv: Chassis, unit: DispatchSpeaker) -> void:
	rv.unlimited_power = false
	rv.current_power = rv.max_power
	unit.network = coverage
	unit.step_work(1.0)
	check(unit.get_status() == "Receiving" and unit.schedule.time_left > 0, "Powered unit schedules the first signal")
	check(unit.power_draw < rv.cabin_light_draw, "Receiver draws less power than one cabin light")
	check(unit.level_db.x < unit.level_db.y and unit.level_db.y < unit.level_db.z, "Three rising volume levels")
	var mic := unit.get_node("HandsetCollision") as CollisionShape3D
	var mic_point := mic.global_position
	check(unit.aims_at_handset(mic_point) and not unit.aims_at_handset(unit.global_position), "Panel and handset have separate aim targets")
	var query := PhysicsRayQueryParameters3D.create(mic_point + unit.global_basis.z, mic_point)
	var hit := unit.get_world_3d().direct_space_state.intersect_ray(query)
	check(hit.get("collider") == unit and unit.aims_at_handset(hit.position), "A real front-facing ray reaches the handset")
	unit.use_panel(unit.global_position)
	check(unit.level == 2, "The default medium position advances to high")
	unit.receive()
	unit.cycle_volume()
	var charge := rv.current_power
	unit.step_work(1.0)
	check(not unit.enabled and unit.schedule.is_stopped() and not unit.speaker.playing and charge == rv.current_power, "Off stops sound, timer and draw")
	unit.use_panel(mic_point)
	check(not unit.replying, "Switched-off unit only clicks")
	unit.cycle_volume()
	check(unit.enabled and unit.level == 0, "Off advances to low")
	unit.cycle_volume()
	rv.current_power = 0
	unit.step_work(1.0)
	unit.key_handset()
	check(not unit.powered and not unit.replying and unit.get_status().begins_with("No power"), "Flat battery prevents reception and local reply")
	rv.current_power = rv.max_power
	charge = rv.current_power
	unit.step_work(1.0)
	check(unit.enabled and unit.level == 1 and is_equal_approx(charge - rv.current_power, unit.power_draw), "Refill preserves volume and resumes metered draw")
	seed(472)
	var expected := randi()
	seed(472)
	unit.receive()
	check(unit.speaker.playing and unit.speaker.stream != null, "Plays a scheduled transmission")
	unit._process(0.1)
	check(not unit.noise.playing, "A clear line carries no static")
	coverage.strength = 0.0
	unit._sample()
	check(unit.get_status() == "Weak signal" and unit.speaker.playing, "Leaving coverage weakens the line without cutting it")
	var routine := _lost(unit)
	check(unit.noise.playing and routine > 0.0 and routine < 0.5, "Far outside coverage a routine broadcast loses some words, not most (%.2f)" % routine)
	unit.speaker.stop()
	unit._finished()
	unit._process(0.1)
	check(not unit.noise.playing, "The line is silent between messages")
	unit.receive()
	check(unit.speaker.playing, "Routine broadcasts still arrive outside coverage")
	unit.insert(SupervisorVoice.due(6))
	var alert := _lost(unit)
	check(unit.inserting and unit.noise.playing and alert == 0.0, "An alert keeps every word over the static")
	unit.speaker.stop()
	unit._finished()
	check(coverage.sampled_point.is_equal_approx(unit.global_position), "Coverage queries the mounted receiver's position")
	coverage.strength = 1.0
	unit._sample()
	unit.receive()
	unit.use_panel(mic_point)
	var first := unit.speaker.stream
	var first_line := unit.schedule.caption
	check(unit.replying and first is AudioStreamWAV and first_line == WordBank.caption(WordBank.tokenize(unit.replies[0])), "Handset interrupts the broadcast with a spoken local answer")
	unit.key_handset()
	check(unit.speaker.stream == first, "Busy handset leaves current reply alone")
	unit.speaker.stop()
	unit.speaker.finished.emit()
	coverage.strength = 0.0
	unit._sample()
	unit.key_handset()
	check(unit.replying and unit.schedule.caption != first_line, "Distinct alternating local answer works without coverage")
	check(randi() == expected, "Receiver audio and sampling preserve gameplay RNG")
	unit.detach_from_support()
	check(not unit.powered and unit.schedule.is_stopped() and not unit.speaker.playing and not unit.noise.playing, "Detaching silences every playback layer")
	unit.confirm_placement(unit.global_transform, rv, rv.get_node("RoofFront"))
	unit.step_work(0.1)
	unit.key_handset()
	check(unit.replying, "Reattaching restores service")
	unit.cycle_volume()
	var saved := unit.capture_item_state()
	unit.restore_item_state(saved)
	check(unit.enabled and unit.level == 1, "Restoring a powered speaker resets the volume to medium")
	unit.step_work(0.1)
	unit.key_handset()

## Share of ten seconds in which the voice sits well below its level.
func _lost(unit: DispatchSpeaker) -> float:
	var level: float = unit.level_db[unit.level] + unit._exterior_gain()
	var lost := 0
	var steps := 600
	for i in 60: unit._process(1.0 / 60.0)
	for i in steps:
		unit._process(1.0 / 60.0)
		if unit.speaker.volume_db < level - unit.dropout_depth_db * 0.5: lost += 1
	return float(lost) / steps

func check_word_bank() -> void:
	var schedule := preload("res://core/audio/broadcast_schedule.tscn").instantiate() as BroadcastSchedule
	var bank := schedule.voice
	check(bank != null and not bank.words.is_empty(), "Broadcasts speak from the generated word bank")
	var rate := -1
	var pcm := true
	for word: AudioStreamWAV in bank.words.values():
		if rate < 0: rate = word.mix_rate
		pcm = pcm and word.format == AudioStreamWAV.FORMAT_16_BITS and not word.stereo and word.mix_rate == rate and not word.data.is_empty()
	check(pcm, "Every word imports as uncompressed 16-bit mono at one rate")
	check(bank.missing(PackedStringArray(WordBank.DIGITS + WordBank.LETTERS)).is_empty(), "Bank holds every digit and call letter")
	schedule.rng.seed = 7
	for draw in 40:
		schedule.draw()
		check(not schedule.caption.begins_with("Relay station") and not "relay station" in schedule.caption, "Without a list the supervisor names no station")
	schedule.stations.assign([{"code": "K7", "power": false}, {"code": "B2", "power": true}])
	for template in schedule.templates:
		if not "{station}" in template: continue
		var named := WordBank.caption(schedule.fill(template))
		check("Kilo 7" in named or "Bravo 2" in named, "Routine broadcasts name listed stations: %s" % named)
		if "{status}" in template: check(("Kilo 7" in named) == ("nominal" in named), "A station's status follows the list")
	var generated := false
	for template in schedule.templates:
		generated = generated or "{" in template
		for draw in 40:
			var missing := bank.missing(schedule.fill(template))
			check(missing.is_empty(), "Template '%s' only uses banked words, missing %s" % [template, missing])
			if not missing.is_empty(): break
	check(generated, "At least one broadcast reads generated values")
	var unit_template := ""
	for template in schedule.templates: if "{unit}" in template: unit_template = template
	var units := {}
	for draw in 12: units[WordBank.caption(schedule.fill(unit_template))] = true
	check(units.size() > 1, "Unit numbers vary between broadcasts")
	var receiver := preload("res://equipment/dispatch_speaker.tscn").instantiate() as DispatchSpeaker
	for line in receiver.replies: check(bank.missing(WordBank.tokenize(line)).is_empty(), "Handset reply '%s' uses banked words" % line)
	receiver.free()
	var tokens := WordBank.tokenize("unit kilo four seven .")
	var clip := bank.compose(tokens, schedule.word_gap, schedule.stop_gap)
	var bytes_per_second := rate * 2
	var expected := 4 * (int(schedule.word_gap * bytes_per_second) & ~1) + (int(schedule.stop_gap * bytes_per_second) & ~1)
	for token in ["unit", "kilo", "four", "seven"]: expected += bank.words[StringName(token)].data.size()
	check(clip != null and clip.mix_rate == rate and clip.data.size() == expected, "Words join back to back with fixed gaps")
	check(schedule.stop_gap > schedule.word_gap, "A sentence break pauses longer than a word break")
	check(WordBank.caption(tokens) == "Unit Kilo 47.", "Caption reads call letters and joined digits")
	check(WordBank.caption(WordBank.tokenize("relay station delta two . end of message .")) == "Relay station Delta 2. End of message.", "Caption keeps sentence case across stops")
	check(schedule.choose_insert(.2, 1.0, 1.0) == schedule.Insert.FOG, "Fog advisory follows observed weather")
	check(schedule.choose_insert(.2, 0.0, 1.0) == -1, "Clear daylight skips the fog advisory")
	for kind in schedule.Insert.values():
		var insert := schedule.play_insert(kind)
		check(insert != null and insert.get_length() > 0 and not schedule.caption.is_empty(), "Interruption includes audio and caption")
		check(_has_ident(insert), "Every interruption opens with the ident")
		check(bank.missing(WordBank.tokenize(schedule.ADVISORIES[kind])).is_empty(), "Advisory words are banked")
	for draw in 12:
		var stream := schedule.draw() as AudioStreamWAV
		check(_has_ident(stream) and not schedule.caption.is_empty(), "Routine broadcasts open with the ident and carry their caption")
	check(not _has_ident(schedule.speak(tokens)), "Handset replies have no ident")
	schedule.free()

func _has_ident(clip: AudioStreamWAV) -> bool:
	var ident := SupervisorVoice.IDENT
	return clip != null and clip.mix_rate == ident.mix_rate and clip.data.size() > ident.data.size() and clip.data.slice(0, ident.data.size()) == ident.data

func check_captions() -> void:
	var settings := root.get_node("GameSettings")
	check(load("res://core/game_settings.gd").DEFAULTS.captions == false, "Broadcast captions default to off")
	var source := AudioStreamPlayer3D.new()
	world.add_child(source)
	source.stream = preload("res://assets/audio/dispatch_voice/word_bank.tres").words[&"unit"]
	source.play()
	settings.set_setting(&"captions", false, false)
	BroadcastCaptions.show_for(source, "Unit Kilo 47.")
	var captions := root.get_node(NodePath(BroadcastCaptions.NODE_NAME)) as BroadcastCaptions
	check(captions != null and not captions._panel.visible, "Captions stay hidden while the setting is off")
	settings.set_setting(&"captions", true, false)
	# process_frame fires before nodes process, so wait one more frame for the caption layer.
	await process_frame
	await process_frame
	check(captions._panel.visible and captions._label.text == "Unit Kilo 47.", "Enabled captions show the broadcast text")
	var exterior_camera := Camera3D.new()
	world.add_child(exterior_camera)
	var room := SubViewport.new()
	room.own_world_3d = true
	world.add_child(room)
	room.add_child(Camera3D.new())
	var radio := AudioStreamPlayer3D.new()
	room.add_child(radio)
	radio.stream = source.stream
	radio.max_distance = 10.0
	radio.play()
	BroadcastCaptions.show_for(radio, "Inside.")
	check(captions.source == source, "An unheard receiver in another world cannot replace the caption")
	var sfx := root.get_node("Sfx")
	sfx.set_listener_viewport(room)
	captions._refresh()
	check(captions.source == radio and captions._label.text == "Inside.", "Changing world follows the audible broadcast")
	radio.position.x = radio.max_distance + 1.0
	captions._refresh()
	check(not captions._panel.visible, "Out-of-range and other-world speech both stay hidden")
	room.free()
	sfx.set_listener_viewport(root)
	captions._refresh()
	check(captions.source == source, "Returning can resume a still-playing line after the room is freed")
	exterior_camera.free()
	source.stop()
	await process_frame
	await process_frame
	check(not captions._panel.visible, "Caption clears when the broadcast stops")
	settings.set_setting(&"captions", false, false)
	source.free()

func check_caption_sources(unit: DispatchSpeaker) -> void:
	var player := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	world.add_child(player)
	player.global_position = unit.global_position
	player.set_physics_process(false)
	var settings := root.get_node("GameSettings")
	settings.set_setting(&"captions", true, false)
	unit.speaker.stop()
	unit._finished()
	unit._sample()
	CAPTION_LAYOUT.use_longest_template(unit.schedule)
	unit.receive()
	await CAPTION_LAYOUT.verify(player, unit.speaker, check)
	unit.speaker.stop()
	settings.set_setting(&"captions", false, false)
	player.queue_free()
