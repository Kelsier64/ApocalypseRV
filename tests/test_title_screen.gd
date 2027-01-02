extends SceneTree
## The terminal, its menu and events, and one-shot choices through dispatch.

const ROLLS := 4000
var failures: Array[String] = []
var title: TitleScreen


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)


func until(condition: Callable, seconds := 20.0) -> bool:
	var limit := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < limit:
		if condition.call(): return true
		await process_frame
	return condition.call()


func key(code: Key, unicode := 0) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.unicode = unicode
	event.pressed = true
	title._input(event)


func write_command(text: String) -> void:
	for character in text: key(KEY_NONE, character.unicode_at(0))


func said() -> String:
	var lines: PackedStringArray = []
	for line in title.feed: lines.append("".join(line.map(func(segment: Array) -> String: return segment[0])))
	return "\n".join(lines)


func title_shown() -> bool:
	return said().contains("█")


func _run() -> void:
	_prints()
	_lines()
	DispatchNetwork.unit = 60
	title = preload("res://title/title_screen.tscn").instantiate()
	title.misprint = &"" # The dice are rolled in _prints; each kind has its turn in _misprints.
	root.add_child(title)
	await _sequence()
	await _menu()
	await _commands()
	await _interrupted()
	await _levels()
	await _events()
	await _small()
	await _misprints()
	await _lost()
	_rare_moment()
	await _cheats()
	await process_frame
	check(UnitHistory.path.is_empty(), "A title that is not the running game opens no history")
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: title prints, prompt, menu and events")
	quit(0 if failures.is_empty() else 1)


func _submit(line: String) -> String:
	title.feed.clear()
	title.prompt()
	write_command(line)
	check(title.typed == line, "Full input fits: " + line)
	key(KEY_ENTER)
	check(await until(func() -> bool: return title.shell), "Back at a prompt after " + line)
	return said().split("\n", true, 1)[1]


func _cheats() -> void:
	check(not (await _submit("help")).contains("cheat"), "Title help hides cheat")
	check((await _submit("help cheat")).contains("cheat: command not found"), "No hidden help")
	var clean := await _submit("cheat")
	for name: String in CheatCommand.TITLE + ["seed"]:
		check(clean.contains(name + ": off"), "Initial state: " + name)
	await _submit("cheat fuel power materials god on")
	await _submit("cheat fuel power")
	var state := await _submit("cheat seed 0")
	check(state.contains("power: off") and state.contains("fuel: off") and state.contains("god: on") and state.contains("seed: 0"), "Flip several and accept seed zero")
	for line in ["cheat true", "cheat status", "cheat god false", "cheat god bad", "cheat god god", "cheat seed 1.5", "cheat seed 9223372036854775808", "cheat seed 1 extra"]:
		await _submit(line)
		check(await _submit("cheat") == state, "Bad input is atomic: " + line)
	for line in ["cheat god fly", "cheat time 12:00", "cheat wind gale", "cheat weather fog"]:
		check((await _submit(line)).contains("not available here"), "RV only: " + line)
	check((await _submit("cheat off")).contains("seed: 0"), "Off clears toggles only")
	check(await _submit("cheat seed off") == clean, "Seed off restores default")
	await _submit("cheat god")
	await _submit("cheat seed 123")
	title.commands.run("reboot")
	title.hurry()
	check(await until(func() -> bool: return title.shell) and await _submit("cheat") == clean, "Reboot drops pending choices")
	title.world_seed = 43
	await _submit("cheat seed 42")
	await _submit("cheat fuel power materials god on")
	var shell := title.commands
	var sent: Array[Node] = []
	title.started.connect(func(world: Node) -> void:
		check(title.world_seed == 43, "Playground default preserved")
		sent.append(world))
	write_command("dispatch --normal")
	key(KEY_ENTER)
	if not await until(func() -> bool: return not sent.is_empty(), 60.0):
		check(false, "Dispatch wakes the world")
		return
	var world := sent[0]
	var rv: Chassis = world.get_node("NewRv/Chassis")
	var player := world.get_node("Player")
	check(world.get_node("WorldGenerator").world_seed == 42, "One seed overrides the playground default")
	check(shell.pending.is_empty() and shell.pending_seed < 0, "Dispatch consumed the choices")
	check(player.recovery.waking_in_printed_body and world.get_node("StartRun").phase == "preparing", "Dispatch wakes on the print bed")
	var commands := RVTerminalCommands.new()
	var context := {"rv": rv, "player": player}
	var report := "\n".join(commands.execute("cheat", context).lines)
	check(report.count("UNLIMITED") == 3 and report.contains("God: ON") and report.contains("Time:") and report.contains("Weather:") and report.contains("Wind:"), "RV reads live dispatch state")
	var mate: CharacterBody3D = preload("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	mate.position = player.position + Vector3.UP * 3.0
	world.add_child(mate)
	TitleScreen._apply_cheats(world, {"god": true})
	check(mate.god_mode and player.god_mode, "A run's cheats cover every player")
	mate.god_mode = false
	var network: DispatchNetwork = world.get_node("DispatchNetwork")
	var fallen := network.deaths
	mate.kill()
	check(await until(func() -> bool: return network.deaths > fallen) and network.deaths == fallen + 1 and not player.is_player_dead, "A teammate's death counts")
	commands.execute("cheat off", context)
	check(not player.god_mode and not rv.unlimited_fuel and not rv.unlimited_power and not rv.unlimited_materials, "RV clears dispatch choices")
	current_scene = null
	world.queue_free()
	await process_frame
	title = preload("res://title/title_screen.tscn").instantiate()
	root.add_child(title)
	title.play(TitleScreen.Mode.LOST)
	title.hurry()
	check(await _submit("cheat") == clean, "A lost unit leaves nothing for the next dispatch")
	title.queue_free()


func _prints() -> void:
	var usual := UnitPrint.new()
	check(usual.misprint.is_empty() and usual.rows == UnitPrint.new().rows, "Every unit gets the same body")
	for kind in UnitPrint.MISPRINTS:
		var body := UnitPrint.new(kind)
		check(body.rows != usual.rows, "%s looks wrong" % kind)
		check(body.rows.all(func(row: PackedInt32Array) -> bool: return row.size() == UnitPrint.COLUMNS), "%s fits its paper" % kind)
	seed(7)
	var wrong := 0
	var kinds: Dictionary[StringName, bool] = {}
	for i in ROLLS:
		var kind := UnitPrint.roll()
		if kind.is_empty(): continue
		wrong += 1
		kinds[kind] = true
	check(absf(float(wrong) / ROLLS - UnitPrint.CHANCE) < UnitPrint.CHANCE * .3, "A wrong body is as rare as intended: %d of %d" % [wrong, ROLLS])
	check(kinds.size() == UnitPrint.MISPRINTS.size(), "Every misprint can happen: %s" % [kinds.keys()])


func _width(line: Array) -> int:
	return "".join(line.map(func(segment: Variant) -> String: return segment if segment is String else segment[0])).length()


## Everything the jobs write fits the narrowest log.
func _lines() -> void:
	var narrow := TitleView.new().feed_columns
	var checks := TitleLog.checks(TitleLog.MIX.size() * 20)
	var good := checks.filter(func(line: Array) -> bool: return line[1][1] == &"ok").size()
	check(good * 2 == checks.size(), "Half of the checks succeed: %d of %d" % [good, checks.size()])
	for lines: Array[Array] in [checks, TitleLog.body_errors(999), TitleLog.write_offs(999, true)]:
		check(not lines.is_empty() and lines.all(func(line: Array) -> bool: return _width(line) <= narrow), "Every line fits the log")
	for kind in TitleLog.BLOCKED: check(TitleLog.BLOCKED[kind].size() == 3, "%s is complete" % kind)


## The failure screen says why nothing was printed, keeps the unit's record, and prints a flawless next unit.
func _lost() -> void:
	var last := title.unit - 1
	UnitHistory.entries.assign([{"unit": last, "cause": "electric shock", "day": 12}])
	title.misprint = &"heads"
	for kind in TitleLog.BLOCKED:
		RunEnding.record = {"bodies": 3, "deliveries": 4, "repaired": 1, "blocked": kind}
		title.play(TitleScreen.Mode.LOST)
		check(await until(func() -> bool: return said().contains("heart0: no pulse")), "The last death starts like the others")
		key(KEY_SPACE, 32)
		check(await until(func() -> bool: return said().contains("Failed to reprint unit%d." % last)), "The reprint fails: %s" % kind)
		check(said().contains(TitleLog.BLOCKED[kind][1]) and not said().contains("heart0"), "The real reason stands on an empty log: %s" % said())
		check(said().contains("Found fabricator.") == TitleLog.BLOCKED[kind][2], "A missing fabricator is not found: %s" % kind)
		check(await until(func() -> bool: return said().contains("Failed to reach command.")), "Nobody answers")
		title.hurry()
		check(await until(func() -> bool: return title.shell), "The failure screen ends at a prompt")
		var rows := title.record_rows()
		check(title.recorded == rows.size() and rows[-1].ends_with(TitleLog.BLOCKED[kind][0]) and rows.has("cause     electric shock"), "The record stays: %s" % [rows])
		check(Array(rows).all(func(row: String) -> bool: return row.length() == 24), "The record is one block: %s" % [rows])
		check(title_shown() and title.printed == title.total and title.body.misprint.is_empty(), "The next unit is printed without a fault")
	title.misprint = &""
	UnitHistory.entries.clear()
	RunEnding.record = {}
	title.pick(title.items().find("main menu"))
	check(title.mode == TitleScreen.Mode.LOST, "The way back is typed first")
	check(await until(func() -> bool: return title.mode == TitleScreen.Mode.MENU), "The terminal starts over as the main menu")
	title.hurry()
	await until(func() -> bool: return title.shell)


## Nobody reports a wrong body, and afterwards it never was wrong.
func _misprints() -> void:
	var usual := UnitPrint.new().rows.duplicate()
	usual.reverse()
	for kind in UnitPrint.MISPRINTS:
		title.misprint = kind
		title.play()
		check(await until(func() -> bool: return title.printed > 20, 30.0) and title.body.misprint == kind, "%s is printed" % kind)
		key(KEY_DOWN)
		check(title.body.misprint.is_empty() and title.paper == usual.slice(0, title.printed), "A key puts %s right while it prints" % kind)
		title.hurry()
		await until(func() -> bool: return title.shell)
		check(title.paper == usual and not said().contains("no errors"), "%s ends as the usual body" % kind)

		title.play()
		await until(func() -> bool: return title.body != null and title._asking, 40.0)
		check(said().contains("cp: no errors found") and title.body.misprint == kind, "The job finds nothing wrong with %s" % kind)
		key(KEY_N, "n".unicode_at(0))
		check(title.body.misprint == kind, "An answer does not end %s" % kind)
		var looked := false
		var limit := Time.get_ticks_msec() + 40000
		while not title.body.misprint.is_empty() and Time.get_ticks_msec() < limit:
			looked = looked or title.events.glance
			await process_frame
		check(looked == (kind != &"handstand"), "%s looks back unless it stands on its hands" % kind)
		check(title.paper == usual and title.printed == title.total and not title.events.glance, "%s turns into the usual body" % kind)
		check(not said().contains("no errors") and not title._asking, "The log forgets %s" % kind)
		title.play()
		await until(func() -> bool: return title.body != null and title._asking, 40.0)
		key(KEY_DOWN)
		check(title.paper == usual and not title._asking and not said().contains("no errors"), "A key during the question ends %s" % kind)
		title.hurry()
		check(await until(func() -> bool: return title.shell), "The job goes on after %s" % kind)
	title.misprint = &""


func _sequence() -> void:
	check(await until(func() -> bool: return title.feed.size() > 3), "The checks run")
	key(KEY_SPACE, 32)
	check(await until(func() -> bool: return said().contains("Failed to reach command.")) and title.feed.size() < TitleScreen.CHECKS, "A key skips the rest of them")
	check(not title._hum.playing, "The machine is silent by then")
	check(await until(func() -> bool: return title_shown(), 30.0) and not said().contains("Failed to reach command."), "The log is cleared before the title")
	check(await until(func() -> bool: return title.printed > 3, 30.0), "The body starts to print")
	check(not title.shell and title.printed < title.total, "The prompt waits for the job")
	title.hurry()
	check(await until(func() -> bool: return title.shell), "The sequence ends at a prompt")
	check(title.printed == title.total and title.paper.size() == title.body.rows.size(), "The body is complete")
	check(said().contains("using unit59") and title_shown(), "The last unit is named under the title")
	title.play()
	check(await until(func() -> bool: return title._asking, 30.0), "The job asks")
	key(KEY_N, "n".unicode_at(0))
	check(await until(func() -> bool: return said().contains("n   (not authorized, assuming yes)"), 5.0), "A no is not accepted")
	title.hurry()
	await until(func() -> bool: return title.shell)


## Every item types its command, and nothing happens before that command runs. Dispatching asks for the difficulty first.
func _menu() -> void:
	key(KEY_DOWN)
	check(title.items()[title.selected] == "settings", "Arrows move the selection")
	key(KEY_ENTER)
	check(title.entering and not title.settings.menu.visible, "The item is typed first")
	check(await until(func() -> bool: return title.settings.menu.visible) and said().contains("# settings"), "Settings open")
	title.settings.menu.close_menu()
	check(not title.settings.menu.visible, "and close")
	await until(func() -> bool: return title.shell)
	key(KEY_UP)
	var before := said()
	key(KEY_ENTER)
	check(title.shell and not title.entering and said() == before, "Dispatching types nothing before the difficulty is picked")
	check(title.choosing and title.items()[title.selected] == "normal" and title.items()[-1] == "back", "and offers the difficulties, normal first")
	key(KEY_ESCAPE)
	check(not title.choosing and title.shell and said().contains("^C") and Difficulty.current == Difficulty.Level.NORMAL, "Escape leaves the list")
	write_command("hal")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = title.view.item_place(0) * title.view.unit_scale
	title._input(click)
	check(title.choosing and title.typed.is_empty() and not said().contains("hal"), "The mouse picks an item, in place of what stood there")
	click.double_click = true
	title._input(click)
	check(title.choosing and not title.entering, "A double click does not pick a difficulty")
	title.pick(title.items().size() - 1)
	check(not title.choosing and title.shell, "Back returns to the menu")
	write_command("dispatch")
	key(KEY_ENTER)
	check(await until(func() -> bool: return title.shell) and title.choosing and said().contains("# dispatch\ndispatch: difficulty not set"), "The typed command without a difficulty is answered and opens the same list")
	key(KEY_ESCAPE)
	await process_frame


func _commands() -> void:
	for command: String in ["help", "ls", "cat log", "cat orders", "cat unit60", "cat nothing", "ps", "kill 60", "kill 59", "kill", "who", "whoami",
			"mail", "ping command", "cp unit59 unit60", "rm unit59", "rm original", "sudo rm unit60", "hello", "./unit60", "dispatch unit59", "dispatch unit61", "dispatch --brutal", "clear"]:
		var before := title.feed.size()
		write_command(command)
		check(title.typed == command, "The prompt takes '%s'" % command)
		key(KEY_ENTER)
		check(await until(func() -> bool: return title.shell and title.typed.is_empty()), "'%s' returns to the prompt" % command)
		check(title.feed.size() > before + 1 or command == "clear", "'%s' is answered" % command)
	write_command("rm unit60")
	key(KEY_ENTER)
	check(await until(func() -> bool: return title.shell and title.body == null or title.printed < title.total), "A removed unit leaves the paper")
	title.play()
	title.hurry()
	check(await until(func() -> bool: return title.shell and title.printed == title.total), "and another one is printed")


## Input does not wait for the job: what is left of it is there at once.
func _interrupted() -> void:
	title.play()
	await until(func() -> bool: return title.feed.size() > 3)
	write_command("ls")
	check(title.shell and title.typed == "ls", "Typing reaches the prompt during the checks")
	check(title_shown() and title.printed == title.total, "with the title and the body in place")
	title.play()
	check(await until(func() -> bool: return title.printed > 3, 40.0), "The body prints again")
	title.pick(0)
	check(title.choosing and title.shell and title.printed == title.total, "So does the menu while a body prints")
	key(KEY_ESCAPE)
	write_command("ping command")
	key(KEY_ENTER)
	write_command("l")
	check(title.shell and title.typed == "l" and said().contains("3 sent, 0 received"), "A slow command is finished by typing on")
	title._type_in("")


## Each difficulty is a whole command. The start itself is covered by the main-scene smoke.
func _levels() -> void:
	title.choose_difficulty()
	var commands := title.entries()
	title.interrupt()
	title.starting = true # Holds the start back, so no world loads.
	title.choose_difficulty()
	title.pick(title.selected)
	check(title.entering, "Picking a difficulty types the command")
	title.pick(title.selected)
	check(not title.entering and said().contains("# " + commands["normal"]), "whole, and picking again finishes the typing")
	title.choosing = false
	for level: String in Difficulty.names():
		title.commands.run(commands[level])
		check(Difficulty.names()[Difficulty.current] == level, "'%s' sets the difficulty" % commands[level])
	title.starting = false
	Difficulty.current = Difficulty.Level.NORMAL
	title.prompt()


func _events() -> void:
	for kind in TitleEvents.RARE:
		write_command("hal")
		var before := said()
		var paper := title.paper.duplicate()
		title.selected = 0
		title.events.play_rare(kind)
		await until(func() -> bool: return said() != before, 12.0)
		check(title.events.rare == kind and said() != before, "%s runs" % kind)
		key(KEY_DOWN)
		check(title.events.rare.is_empty() and said() == before and title.paper == paper, "A key ends %s and puts everything back" % kind)
		check(title.selected == 1 and title.shell and title.typed == "hal", "and still does its work")
		write_command("o")
		check(title.typed == "halo", "Typing goes on after %s" % kind)
		title._type_in("")
		await create_timer(0.1).timeout
		check(title.events.rare.is_empty() and title.shell, "%s does not come back" % kind)
	title.events.play_rare(&"neck")
	await create_timer(0.5).timeout
	title.selected = 1
	key(KEY_ENTER)
	check(title.entering and title.events.rare.is_empty(), "The menu answers at once during an event")
	check(await until(func() -> bool: return title.settings.menu.visible), "and its command runs")
	title.settings.menu.close_menu()
	await until(func() -> bool: return title.shell)


func _small() -> void:
	var rows := title.body.render()
	title.events.stand()
	title.events.play_small(&"tilt")
	await create_timer(0.9).timeout
	var tilted := title.paper.duplicate()
	key(KEY_SHIFT)
	title.events.disturb()
	title.events.near = 0
	title.events._pose(0.0)
	rows.reverse()
	check(tilted != rows and title.paper == rows, "The head tilts and straightens")
	title.events.play_small(&"tilt")
	await until(func() -> bool: return absf(title.events.tilt) == TitleEvents.TILT)
	await until(func() -> bool: return absf(title.events.tilt) < TitleEvents.TILT)
	check(title.events.tilt == 0.0 and title.paper == rows, "Left alone, the head is back at once")
	title.events.watching = false
	title.events.play_small(&"eyes")
	check(title.events.glance, "The eyes open")
	check(await until(func() -> bool: return title.events.lid == TitleEvents.Lid.SHUT) and await until(func() -> bool: return not title.events.glance), "blink and close")
	for i in 20: title.events._step_closer()
	check(title.events.at_border() and title.events.near == title.events.reach(), "It comes closer only as far as the border")


## No rare event in the first two minutes, and only one per session.
func _rare_moment() -> void:
	TitleEvents.spent = false
	title.events.waited = 0.0
	title.events._until_small = INF
	for i in int(TitleEvents.FIRST_WAIT + TitleEvents.MINUTE) - 1: title.events.idle(1.0)
	check(not TitleEvents.spent and title.events.rare.is_empty(), "Two quiet minutes come first")
	for i in 60 * 400:
		title.events.idle(1.0)
		if TitleEvents.spent: break
	check(TitleEvents.spent and not title.events.rare.is_empty(), "Someone who stays long enough sees one")
	title.events.disturb()
	for i in 60 * 400: title.events.idle(1.0)
	check(title.events.rare.is_empty(), "and only one")
