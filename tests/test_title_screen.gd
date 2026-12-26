extends SceneTree
## The terminal without a world: prints by seed, the prompt, the menu, and input during the events.

const SEEDS := 60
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
	title.print_seed = 5
	root.add_child(title)
	await _sequence()
	await _menu()
	await _commands()
	await _events()
	await _small()
	_rare_moment()
	title.queue_free()
	await process_frame
	check(UnitHistory.path.is_empty(), "A title that is not the running game opens no history")
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: title prints, prompt, menu and events")
	quit(0 if failures.is_empty() else 1)


func _prints() -> void:
	var damaged: Array[int] = [0, 0]
	var kinds: Dictionary[StringName, bool] = {}
	var units: Array[int] = [UnitHistory.FIRST_UNIT, UnitHistory.FIRST_UNIT + 60]
	for which in 2:
		for rolled in SEEDS:
			var body := UnitPrint.new(units[which], rolled)
			var again := UnitPrint.new(units[which], rolled)
			if body.rows != again.rows or body.notes != again.notes or body.misprints != again.misprints:
				check(false, "Unit %d seed %d prints the same twice" % [units[which], rolled])
			var notes := Array(body.notes).filter(func(note: String) -> bool: return not note.is_empty())
			if body.misprints.is_empty() != notes.is_empty() or body.misprints.size() > UnitPrint.MOST:
				check(false, "Unit %d seed %d reports what went wrong: %s, %s" % [units[which], rolled, body.misprints, notes])
			if body.rows.size() != body.total() or body.rows.any(func(row: PackedInt32Array) -> bool: return row.size() != UnitPrint.COLUMNS):
				check(false, "Unit %d seed %d fits its paper" % [units[which], rolled])
			damaged[which] += body.misprints.size()
			for kind in body.misprints: kinds[kind] = true
	check(damaged[1] > damaged[0], "Later units come out worse: %s" % [damaged])
	check(UnitPrint.chance(units[1]) > UnitPrint.chance(units[0]) and UnitPrint.chance(100000) <= 1.0, "The chance rises and stays a chance")
	check(kinds.size() == UnitPrint.KINDS.size(), "Every misprint can happen: %s" % [kinds.keys()])
	check(UnitPrint.new(90, 1).rows != UnitPrint.new(90, 2).rows, "Seeds differ")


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
