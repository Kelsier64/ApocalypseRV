extends SceneTree

const CAPTION_LAYOUT := preload("res://tests/support/broadcast_caption_layout.gd")
const NIGHT: PackedStringArray = [SupervisorReminders.NIGHT]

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
	check_reminders()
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
			check_briefing(speaker)
			speaker.remind(NIGHT)
			check(speaker.speaker.playing, "A powered receiver passes on a reminder")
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
	check(is_equal_approx(network.coverage_gap(Vector3.ZERO), -rules.coverage_radius), "The opening station is covered")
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

## The supervisor's private line: alerts cut reminders, never each other or a reading.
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
	unit.remind(NIGHT)
	unit.remind(PackedStringArray([SupervisorReminders.FOG]))
	var reminder := unit.speaker.stream
	check(_has_ident(reminder) and unit.caption == WordBank.caption(WordBank.tokenize(NIGHT[0])), "A reminder opens with the network ident")
	network.dispatch.quota.phase_changed.connect(network._phase_changed)
	network.dispatch.quota.deadline = 0.0
	network.dispatch.quota.phase = DispatchQuota.Phase.ON_TIME
	network.dispatch.quota.update(1.0, Vector2.ZERO)
	check(unit.inserting and unit.speaking() and unit.speaker.stream != reminder, "An overdue quota breaks into a reminder")
	var alert := unit.speaker.stream as AudioStreamWAV
	var lead: PackedByteArray = SupervisorVoice.ALERT.data
	check(SupervisorVoice.ALERT.format == alert.format and SupervisorVoice.ALERT.mix_rate == alert.mix_rate and alert.data.slice(0, lead.size()) == lead, "An alert opens with the attention tone")
	check(unit.speaker.stream == alert and unit.key_handset() == "Line busy", "Nothing local cuts an alert short")
	unit.insert(SupervisorVoice.due(6))
	check(unit.speaker.stream == alert, "A second alert waits its turn")
	unit._finished()
	unit._process(0.0)
	check(unit.inserting and unit.speaker.stream != alert and not _has_ident(unit.speaker.stream), "The waiting alert goes ahead of the waiting reminder")
	unit._finished()
	unit._process(0.0)
	check(unit.inserting and unit.caption == WordBank.caption(WordBank.tokenize(SupervisorReminders.FOG)), "The waiting reminder comes last")
	unit.speaker.stop()
	unit._finished()
	for i in 600: unit._process(1.0)
	check(not unit.speaking() and not unit.inserting, "Without an event the supervisor says nothing")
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

## The supervisor speaks up when something happens, and once.
func check_reminders() -> void:
	var rules := DispatchNetwork.rules()
	var place := Node3D.new()
	world.add_child(place)
	var rv := Node3D.new()
	rv.name = "NewRv"
	var chassis := Node3D.new()
	chassis.name = "Chassis"
	rv.add_child(chassis)
	place.add_child(rv)
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.running = false
	place.add_child(clock)
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, rules, RelayDirectory.known_recipes(), "")
	place.add_child(network)
	var said: Array[String] = []
	network.reminded.connect(func(lines: PackedStringArray) -> void: said.append(lines[0]))
	var alerts: Array = []
	network.announced.connect(func(lines: PackedStringArray, _urgent: bool) -> void: alerts.append(lines))
	var look := func(times := 4) -> Array[String]:
		said.clear()
		for i in times: network.reminders.update(network)
		return said.duplicate()
	var dry := Vector3(0, 0, WorldWeather.FOG_NONE)
	clock.set_time(1, 12)
	clock.weather.set_weather(dry, true)
	check(look.call().is_empty(), "In clear daylight the supervisor has nothing to say")
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_MEDIUM), true)
	check(look.call() == [SupervisorReminders.FOG], "Fog is announced once as it sets in: %s" % [said])
	clock.weather.set_weather(dry, true)
	check(look.call().is_empty(), "Clearing fog is not news")
	clock.set_time(1, 23)
	check(look.call() == [SupervisorReminders.NIGHT], "Darkness is announced once as it falls: %s" % [said])
	clock.set_time(2, 12)
	look.call()
	clock.set_time(2, 23)
	check(look.call().size() == 1, "The next night has its own reminder")
	chassis.position = Vector3(rules.leave_radius + 10.0, 0, 0)
	check(look.call() == [SupervisorReminders.predecessor(DispatchNetwork.unit)], "Leaving the shelter names the unit before this one: %s" % [said])
	chassis.position = Vector3.ZERO
	look.call()
	chassis.position = Vector3(rules.leave_radius + 10.0, 0, 0)
	check(look.call().is_empty(), "It is said once in a run")
	var misread := 0
	var total := 200
	for number in range(1, total + 1):
		var giant := Giant.at(chassis.position + Vector3(0, 0, rules.giant_range + 50.0), number)
		place.add_child(giant)
		check(look.call(1).is_empty(), "A distant giant is not mentioned")
		giant.position.z -= 100.0
		var lines: Array[String] = look.call()
		check(lines.is_empty() or lines == [SupervisorReminders.misread(giant)], "One giant is reported at most once: %s" % [lines])
		check(lines.is_empty() or SupervisorVoice.BANK.missing(WordBank.tokenize(lines[0])).is_empty(), "The report is banked")
		misread += lines.size()
		giant.free()
	check(absf(float(misread) / total - rules.giant_chance) < 0.1, "Some giants are taken for working units (%d of %d)" % [misread, total])
	check(alerts.is_empty(), "Reminders never touch quota, demands or strikes")
	place.free()

func check_device(rv: Chassis, unit: DispatchSpeaker) -> void:
	rv.unlimited_power = false
	rv.current_power = rv.max_power
	unit.network = coverage
	unit.step_work(1.0)
	check(unit.get_status() == "Receiving" and not unit.speaker.playing, "A powered unit waits in silence")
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
	unit.remind(NIGHT)
	unit.cycle_volume()
	var charge := rv.current_power
	unit.step_work(1.0)
	check(not unit.enabled and not unit.speaker.playing and charge == rv.current_power, "Off stops sound and draw")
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
	unit.remind(NIGHT)
	check(unit.speaker.playing and unit.speaker.stream != null, "Plays a reminder")
	unit._process(0.1)
	check(not unit.noise.playing, "A clear line carries no static")
	coverage.strength = 0.0
	unit._sample()
	check(unit.get_status() == "Weak signal" and unit.speaker.playing, "Leaving coverage weakens the line without cutting it")
	var broken := _lost(unit)
	check(unit.noise.playing and broken > 0.0 and broken < 0.5, "Far outside coverage a reminder loses some words, not most (%.2f)" % broken)
	unit.speaker.stop()
	unit._finished()
	unit._process(0.1)
	check(not unit.noise.playing, "The line is silent between messages")
	unit.remind(NIGHT)
	check(unit.speaker.playing, "Reminders still arrive outside coverage")
	unit.insert(SupervisorVoice.due(6))
	var alert := _lost(unit)
	check(unit.inserting and unit.noise.playing and alert == 0.0, "An alert keeps every word over the static")
	unit.speaker.stop()
	unit._finished()
	check(coverage.sampled_point.is_equal_approx(unit.global_position), "Coverage queries the mounted receiver's position")
	coverage.strength = 1.0
	unit._sample()
	unit.remind(NIGHT)
	unit.use_panel(mic_point)
	var first := unit.speaker.stream
	var first_line := unit.caption
	check(unit.replying and first is AudioStreamWAV and first_line == WordBank.caption(WordBank.tokenize(unit.replies[0])), "The handset interrupts a reminder with a spoken local answer")
	check(not _has_ident(first), "Handset replies have no ident")
	unit.key_handset()
	check(unit.speaker.stream == first, "Busy handset leaves current reply alone")
	unit.speaker.stop()
	unit.speaker.finished.emit()
	coverage.strength = 0.0
	unit._sample()
	unit.key_handset()
	check(unit.replying and unit.caption != first_line, "Distinct alternating local answer works without coverage")
	check(randi() == expected, "Receiver audio and sampling preserve gameplay RNG")
	unit.detach_from_support()
	check(not unit.powered and not unit.speaker.playing and not unit.noise.playing, "Detaching silences every playback layer")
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

func check_briefing(unit: DispatchSpeaker) -> void:
	var clip := OpeningBriefing.CLIP
	var ident := SupervisorVoice.IDENT
	check(clip.mix_rate == ident.mix_rate and not clip.stereo and clip.format == AudioStreamWAV.FORMAT_16_BITS,
		"The recorded order can share PCM samples with the reminder ident")
	unit.play_briefing()
	check(unit.speaking() and unit.inserting and unit.speaker.stream == clip and unit.caption.is_empty(),
		"The music starts without an extra ident or a caption revealing the message")
	check(unit.key_handset() == "Line busy", "The handset cannot cut the welcome short")
	check(OpeningBriefing.caption_at(3.0) == "Welcome, driver!" and OpeningBriefing.caption_at(25.0).is_empty()
		and OpeningBriefing.caption_at(27.0) == "Driver replacement complete.", "The ident separates the tape and supervisor captions")
	var demo: AudioStreamWAV = load("res://assets/audio/dispatch_speaker/relay_k7_repair.wav")
	check(demo.format == clip.format and demo.mix_rate == clip.mix_rate and not demo.stereo, "The demo's repair line can join the recording's samples")
	var line := SupervisorVoice.IDENT
	var other := OpeningBriefing.record_with_repair(line, "Other repair.")
	var after := OpeningBriefing.REPAIR_START + line.get_length()
	var parts: String = OpeningBriefing.CUES[OpeningBriefing.PARTS_START]
	check(OpeningBriefing.caption_at(OpeningBriefing.REPAIR_START + 0.01, other.cues) == "Other repair."
		and OpeningBriefing.caption_at(after - 0.01, other.cues) == "Other repair."
		and OpeningBriefing.caption_at(after + 0.01, other.cues) == parts, "Another repair line moves the later captions with it")
	var tail := roundi(OpeningBriefing.PARTS_START * clip.mix_rate) * 2
	check(other.clip.data.slice(-(clip.data.size() - tail)) == clip.data.slice(tail)
		and is_equal_approx(other.clip.get_length(), clip.get_length() + after - OpeningBriefing.PARTS_START),
		"Only the repair line of the recording changes")
	unit._on_service_stopped()
	unit.play_briefing()
	check(not unit.speaking() and not unit.inserting, "Power loss ends the recording and prevents a restart")
	unit.step_work(0.1)
	unit.remind(PackedStringArray([OpeningBriefing.ORDER]))
	var repeat := unit.speaker.stream as AudioStreamWAV
	var last := WordBank.caption(WordBank.tokenize(OpeningBriefing.ORDER))
	check(unit.caption == last and OpeningBriefing.caption_at(OpeningBriefing.ORDER_START) == last, "The reminder repeats the last instruction")
	check(_has_ident(repeat) and repeat.data.slice(ident.data.size()) == clip.data.slice(
		roundi(OpeningBriefing.ORDER_START * clip.mix_rate) * 2, roundi(OpeningBriefing.ORDER_END * clip.mix_rate) * 2),
		"The repeat uses the full sentence from the recording after one ident")
	unit.speaker.stop()
	unit._finished()

func check_word_bank() -> void:
	var bank := SupervisorVoice.BANK
	check(bank != null and not bank.words.is_empty(), "Broadcasts speak from the generated word bank")
	var rate := -1
	var pcm := true
	for word: AudioStreamWAV in bank.words.values():
		if rate < 0: rate = word.mix_rate
		pcm = pcm and word.format == AudioStreamWAV.FORMAT_16_BITS and not word.stereo and word.mix_rate == rate and not word.data.is_empty()
	check(pcm, "Every word imports as uncompressed 16-bit mono at one rate")
	check(bank.missing(PackedStringArray(WordBank.DIGITS + WordBank.LETTERS)).is_empty(), "Bank holds every digit and call letter")
	for line in [SupervisorReminders.FOG, SupervisorReminders.NIGHT, SupervisorReminders.predecessor(DispatchNetwork.unit)]:
		check(bank.missing(WordBank.tokenize(line)).is_empty(), "Reminder '%s' uses banked words" % line)
	check(SupervisorReminders.predecessor(1).begins_with("unit kilo nine nine ."), "The unit before the first is the last of the round")
	var receiver := preload("res://equipment/dispatch_speaker.tscn").instantiate() as DispatchSpeaker
	for line in receiver.replies: check(bank.missing(WordBank.tokenize(line)).is_empty(), "Handset reply '%s' uses banked words" % line)
	receiver.free()
	var tokens := WordBank.tokenize("unit kilo four seven .")
	var clip := bank.compose(tokens, SupervisorVoice.WORD_GAP, SupervisorVoice.STOP_GAP)
	var bytes_per_second := rate * 2
	var expected := 4 * (int(SupervisorVoice.WORD_GAP * bytes_per_second) & ~1) + (int(SupervisorVoice.STOP_GAP * bytes_per_second) & ~1)
	for token in ["unit", "kilo", "four", "seven"]: expected += bank.words[StringName(token)].data.size()
	check(clip != null and clip.mix_rate == rate and clip.data.size() == expected, "Words join back to back with fixed gaps")
	check(SupervisorVoice.STOP_GAP > SupervisorVoice.WORD_GAP, "A sentence break pauses longer than a word break")
	check(WordBank.caption(tokens) == "Unit Kilo 47.", "Caption reads call letters and joined digits")
	check(WordBank.caption(WordBank.tokenize("relay station delta two . end of message .")) == "Relay station Delta 2. End of message.", "Caption keeps sentence case across stops")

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
	unit.remind(CAPTION_LAYOUT.longest())
	await CAPTION_LAYOUT.verify(player, unit.speaker, check)
	unit.speaker.stop()
	settings.set_setting(&"captions", false, false)
	player.queue_free()
