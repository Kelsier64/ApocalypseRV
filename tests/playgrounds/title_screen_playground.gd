extends Node
## The title and failure screens without waiting for their rare moments. Nothing here writes the
## player's unit history: only the game's own start opens that file.
const MENU := "Main menu"
const LOST := "Failure screen"
const SHOTS := "res://.godot/title-captures"
const Gallery := preload("support/gallery_capture.gd")

var title: TitleScreen


func _ready() -> void:
	if Gallery.active(): Gallery.prepare(get_window(), true)
	get_window().title = "ApocalypseRV - Title Screen"
	var active := PlaygroundControls.scenario(MENU)
	DispatchNetwork.unit = 48
	var misprint := &"roll"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--unit="): DispatchNetwork.unit = argument.trim_prefix("--unit=").to_int()
		if argument.begins_with("--misprint="): misprint = StringName(argument.trim_prefix("--misprint="))
	UnitHistory.entries.assign([{"unit": DispatchNetwork.unit - 1, "cause": "strike", "day": 6}])
	RunEnding.fresh = active == LOST
	RunEnding.denied = true # The unit above was lost to a strike.
	RunEnding.record = {"bodies": 5, "deliveries": 7, "repaired": 2, "blocked": &"vehicle"}
	title = preload("res://title/title_screen.tscn").instantiate()
	title.misprint = misprint
	add_child(title)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.note("Open this tab with settings in the menu. Any key ends an event, so watch without touching anything.")
	controls.scenarios([MENU, LOST], active)
	controls.section("Print")
	controls.button("Skip to the prompt", title.hurry)
	controls.button("Print another body", _print.bind(&"roll"))
	controls.buttons([["Two heads", _print.bind(&"heads")], ["Long neck", _print.bind(&"neck")], ["Handstand", _print.bind(&"handstand")]])
	controls.buttons([["Unit 48", _as_unit.bind(48)], ["Unit 60", _as_unit.bind(60)], ["Unit 90", _as_unit.bind(90)]])
	controls.section("Lose the unit")
	controls.buttons([["Strike", _lose.bind("strike", &"vehicle")], ["No power", _lose.bind("raker", &"power")], ["No material", _lose.bind("unknown", &"material")]])
	controls.section("Once settings close")
	controls.buttons([["It is gone", _later.bind(true, &"gone")], ["It looks out", _later.bind(true, &"face")],
		["Still printing", _later.bind(true, &"neck")], ["Someone types", _later.bind(true, &"typing")]])
	controls.buttons([["Eyes open", _later.bind(false, &"eyes")], ["Head tilt", _later.bind(false, &"tilt")], ["Closer", _later.bind(false, &"closer")]])
	print("TITLE_PLAYGROUND_READY scenario=", active, " unit=", title.unit)
	if Gallery.active() or "--capture" in OS.get_cmdline_user_args(): _capture()


func _as_unit(unit: int) -> void:
	DispatchNetwork.unit = unit
	title.play()


func _print(misprint: StringName) -> void:
	title.settings.menu.close_menu()
	title.misprint = misprint
	title.play(TitleScreen.Mode.MENU)


func _lose(cause: String, blocked: StringName) -> void:
	title.settings.menu.close_menu()
	UnitHistory.entries.assign([{"unit": DispatchNetwork.unit - 1, "cause": cause, "day": 6}])
	RunEnding.denied = cause == "strike"
	RunEnding.record.blocked = blocked
	title.play(TitleScreen.Mode.LOST)


func _later(rare: bool, kind: StringName) -> void:
	title.settings.menu.close_menu()
	title.hurry()
	await _pass(1.0)
	if rare: title.events.play_rare(kind)
	else: title.events.play_small(kind)


func _pass(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _capture() -> void:
	if Gallery.active():
		await _until(func() -> bool: return title.shell)
		await Gallery.finish(get_window())
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOTS))
	if title.mode == TitleScreen.Mode.LOST:
		await _until(func() -> bool: return title.shell)
		await _shot("lost")
		get_tree().quit()
		return
	await _until(func() -> bool: return title.printed > 24)
	await _shot("print")
	await _until(func() -> bool: return title.shell)
	await _shot("title")
	title.pick(0)
	await _until(func() -> bool: return title.choosing and title.shell)
	await _shot("difficulty")
	title.interrupt()
	for command in ["help", "ls", "cat orders", "cat unit%d" % title.unit, "cat log", "whoami", "ps", "kill %d" % title.unit, "sudo ls", "hello"]:
		title.enter(command)
		await _until(func() -> bool: return title.shell)
	await _shot("shell")
	title.events.play_small(&"eyes")
	await _pass(.4)
	await _shot("eyes")
	await _pass(2.5)
	title.events.play_small(&"tilt")
	await _pass(1.4)
	await _shot("tilt")
	await _pass(3.0)
	for i in 8: title.events._step_closer()
	await _shot("closer")
	title.events.near = 0
	title.events._pose(0.0)
	for kind: StringName in TitleEvents.RARE:
		title.events.play_rare(kind)
		await _until(func() -> bool: return title.events.hole == 3 or title.events.looking or title.feed.size() > 0 and kind == &"typing" and title.feed.back().size() == 2)
		if title.events.hole == 3:
			await _pass(1.6)
			await _shot("event_gone_closer")
			await _until(func() -> bool: return title.events.found)
		await _pass(.5)
		await _shot("event_%s" % kind)
		await _until(func() -> bool: return title.events.rare.is_empty())
	await _shot("after")
	for kind in UnitPrint.MISPRINTS:
		title.misprint = kind
		title.play()
		await _until(func() -> bool: return title.events.glance or kind == &"handstand" and title.body != null and title._asking)
		await _pass(1.0)
		await _shot("misprint_%s" % kind)
	await _until(func() -> bool: return title.body.misprint.is_empty())
	await _shot("misprint_after")
	get_tree().quit()


func _until(done: Callable) -> void:
	while not done.call(): await get_tree().process_frame


func _shot(shot: String) -> void:
	for i in 2: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [SHOTS, shot])
	print("SHOT ", shot)
