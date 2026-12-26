extends SceneTree
## The terminal without a world: prints by seed, the prompt, the menu, and input during the events.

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


func _run() -> void:
	_prints()
	DispatchNetwork.unit = 60
	title = preload("res://title/title_screen.tscn").instantiate()
	title.misprint = &"" # The dice are rolled in _prints; each kind has its turn in _misprints.
	root.add_child(title)
	await _sequence()
	await _menu()
	await _commands()
	await _events()
	await _small()
	await _misprints()
	_rare_moment()
	title.queue_free()
	await process_frame
	check(UnitHistory.path.is_empty(), "A title that is not the running game opens no history")
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: title prints, prompt, menu and events")
	quit(0 if failures.is_empty() else 1)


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
		await until(func() -> bool: return title._asking, 40.0)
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
		await until(func() -> bool: return title._asking, 40.0)
		key(KEY_DOWN)
		check(title.paper == usual and not title._asking and not said().contains("no errors"), "A key during the question ends %s" % kind)
		title.hurry()
		check(await until(func() -> bool: return title.shell), "The job goes on after %s" % kind)
	title.misprint = &""


func _sequence() -> void:
	check(await until(func() -> bool: return title.printed > 3, 30.0), "The body starts to print")
	check(not title.shell and title.printed < title.total, "The prompt waits for the job")
	title.hurry()
	check(await until(func() -> bool: return title.shell), "The sequence ends at a prompt")
	check(title.printed == title.total and title.paper.size() == title.body.rows.size(), "The body is complete")
	check(said().contains("unit59: killed by ") and title.title_shown(), "The last unit is named under the title")
	title.play()
	check(await until(func() -> bool: return title._asking, 30.0), "The job asks")
	key(KEY_N, "n".unicode_at(0))
	check(await until(func() -> bool: return said().contains("n   (not authorized, assuming yes)"), 5.0), "A no is not accepted")
	title.hurry()
	await until(func() -> bool: return title.shell)


func _menu() -> void:
	key(KEY_DOWN)
	check(title.items()[title.selected] == "settings", "Arrows move the selection")
	key(KEY_ENTER)
	check(title.settings.menu.visible, "Settings open")
	title.settings.menu.close_menu()
	check(not title.settings.menu.visible, "and close")
	key(KEY_UP)
	key(KEY_ENTER)
	check(title.choosing and title.items()[title.selected] == "normal" and title.items()[-1] == "back", "Dispatching asks for the difficulty, normal first")
	key(KEY_ESCAPE)
	check(not title.choosing and Difficulty.current == Difficulty.Level.NORMAL, "Escape leaves the list")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = title.view.item_place(0) * title.view.unit_scale
	title._input(click)
	check(title.choosing, "The mouse picks an item")
	title.pick(title.items().size() - 1)
	check(not title.choosing, "Back returns to the menu")
	await process_frame


func _commands() -> void:
	for command: String in ["help", "ls", "cat log", "cat orders", "cat unit60", "cat nothing", "ps", "kill 60", "kill 59", "kill", "who", "whoami",
			"mail", "ping command", "cp unit59 unit60", "rm unit59", "rm original", "sudo rm unit60", "hello", "./unit60", "clear"]:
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
	check(title.settings.menu.visible and title.events.rare.is_empty(), "The menu answers at once during an event")
	title.settings.menu.close_menu()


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