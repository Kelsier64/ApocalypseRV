class_name TitleScreen
extends Node
## The main menu, and after a lost run the failure screen: a terminal that prints the next unit.
## No world exists behind it. Starting a unit loads one while the terminal keeps working on top.
## This node owns the sequence, the menu, the input and the start. The text of its jobs, the shell's
## answers, the rare events and the drawing are in their own scripts.

signal ticked ## Once per frame, after the clock moved. Every sequence waits on it.
signal started(world: Node) ## The unit is awake in its world and this screen is gone.

enum Mode { MENU, LOST }
const WORLD := "res://world/main_world.tscn"
const PROMPT := 1.5 ## Seconds a question waits for an answer.
const TYPING := .028
const CHECKS := 54 ## Lines the main menu starts with.
const CHECK_PACE := Vector3(.2, .92, .06) ## Seconds to the second line, how much each later gap shrinks, and the shortest gap.
const ERROR_PACE := Vector3(.33, .82, .034)
const CLOSE_PACE := Vector3(.26, .97, .2)
const HUSH := 1.5 ## Silence before the terminal finds nobody.
const TITLE_WORDS: Array[String] = ["FATAL", "COPY", "ERROR"]
const TITLE_LETTERS := {"F": [31, 1, 1, 15, 1, 1, 1], "A": [14, 17, 17, 31, 17, 17, 17], "T": [31, 4, 4, 4, 4, 4, 4],
	"L": [1, 1, 1, 1, 1, 1, 31], "C": [14, 17, 1, 1, 1, 17, 14], "O": [14, 17, 17, 17, 17, 17, 14], "P": [15, 17, 17, 15, 1, 1, 1],
	"Y": [17, 17, 10, 4, 4, 4, 4], "E": [31, 1, 1, 15, 1, 1, 31], "R": [15, 17, 17, 15, 5, 9, 17]}
const INPUT_LIMIT := 39
const FEED_KEPT := 200
# What the terminal reports once this share of the world has loaded.
const LOADING: Array[Array] = [[.0, "ok", "Found unit%d."], [.05, "bad", "Failed to load current map."], [.09, "ok", "Using last map."],
	[.2, "bad", "Failed to find supply route."], [.3, "ok", "Using last route."], [.45, "bad", "Failed to reach reception."],
	[.55, "ok", "Using last known position."], [.7, "bad", "Failed to confirm recipient."], [.8, "ok", "Sending anyway."]]

var mode := Mode.MENU
var clock := 0.0
var unit := 0 ## The one being printed.
var body: UnitPrint
var misprint := &"roll" ## What comes out wrong in the next bodies: a kind, nothing, or whatever the dice say.
var world_seed := -1 ## Fixes the world of the next start when not negative.
var paper: Array[PackedInt32Array] = [] ## What is on the paper so far, from the soles up.
var printed := 0 ## Rows done.
var total := UnitPrint.ROWS
var head_column := 0
var job := ""
var feed: Array[Array] = [] ## Lines of [text, colour] segments.
var typed := ""
var shell := false ## The prompt takes a command.
var entering := false ## The menu is typing one.
var cursor := true
var selected := 0
var choosing := false ## The difficulty list replaces the menu.
var pointer := Vector2(300, 300) ## What the eyes follow, in the view's units.
var spread := 0.0 ## Characters covering the screen at the end of the start.
var black := false
var starting := false
var events: TitleEvents
var commands: TitleShell
var jobs := TitleJobs.new()
var recorded := 0 ## Rows of the lost unit's record shown so far.
var view: TitleView
var settings: Node
var _run: TitleBeat
var _asking := false
var _answer := ""
var _skip := false ## Ends the run of lines being written.
var _layer := CanvasLayer.new()
var _hum := AudioStreamPlayer.new()
var _tick := AudioStreamPlayer.new()
var _head := AudioStreamPlayer.new()
var _last_tick := 0.0
var _held: Dictionary[Node, Node.ProcessMode] = {}
var coop_notice := "" ## What the co-op link last had to say.


func _ready() -> void:
	if RunEnding.fresh: mode = Mode.LOST
	elif UnitHistory.path.is_empty() and get_tree().current_scene == self: UnitHistory.open()
	RunEnding.fresh = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_layer.layer = 50
	add_child(_layer)
	view = TitleView.new()
	view.screen = self
	_layer.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings = preload("res://title/settings_host.gd").new()
	add_child(settings)
	events = TitleEvents.new(self)
	commands = TitleShell.new(self)
	_prepare_sound()
	CoopEntry.bind(self)
	play()


func _process(delta: float) -> void:
	clock += delta
	ticked.emit()
	if _hum.playing: jobs.run(delta, 4 if mode == Mode.LOST else 8)
	events.idle(delta)
	view.queue_redraw()


# ---- Sound: a machine left running, and nothing else ----

func _prepare_sound() -> void:
	var hum: AudioStreamWAV = preload("res://assets/audio/title/hum.wav").duplicate()
	var motor: AudioStreamWAV = preload("res://assets/audio/fabricator/x_motor.wav").duplicate()
	for loop in [hum, motor]:
		loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
		loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
	_hum.stream = hum
	_hum.volume_db = -26.0
	_head.stream = motor
	_head.volume_db = -30.0
	_tick.stream = preload("res://assets/audio/title/tick.wav")
	_tick.volume_db = -24.0
	for player: AudioStreamPlayer in [_hum, _tick, _head]:
		player.bus = &"Self" # The one bus that stays audible while the world is held silent.
		add_child(player)


func _machine(on: bool) -> void:
	if on == _hum.playing: return
	if on: _hum.play()
	else:
		for player: AudioStreamPlayer in [_hum, _tick, _head]: player.stop()


# ---- Log ----

func put(segments: Array) -> Array:
	var line: Array = []
	for segment: Variant in segments: line.append([segment, &"fg"] if segment is String else [segment[0], segment[1]])
	feed.append(line)
	if feed.size() > FEED_KEPT: feed.pop_front()
	if _hum.playing and clock - _last_tick > .03:
		_last_tick = clock
		_tick.pitch_scale = randf_range(.94, 1.06)
		_tick.play()
	return line


func say(text: String) -> Array:
	return put([text])


func warn(text: String) -> Array:
	return put([[text, &"warn"]])


func ok(text: String) -> Array:
	return put(TitleLog.tagged("  OK  ", &"ok", text))


func failed(text: String) -> Array:
	return put(TitleLog.tagged("FAILED", &"bad", text))


## A prompt line. Its last segment is what gets typed.
func prompt_line() -> Array:
	return put([["root@dispatch", &"user"], ":", ["~", &"path"], "# ", ""])


func prompt() -> void:
	typed = ""
	prompt_line()
	shell = true


func type(beat: TitleBeat, command: String) -> bool:
	var line := prompt_line()
	if not await beat.wait(.35): return false
	for character in command:
		line[4][0] += character
		if not await beat.wait(TYPING): return false
	return await beat.wait(.25)


## Asks and waits. Nobody answers, so the job goes on; it goes on after a no as well.
func confirm(beat: TitleBeat, question := "Continue?") -> bool:
	var line := put([question + " [Y/n] "])
	_answer = ""
	_asking = true
	var left := PROMPT
	while left > 0.0 and _answer.is_empty() and await beat.wait(.05): left -= .05
	if not beat.alive: return false
	_asking = false
	line.append([_answer if not _answer.is_empty() else "y", &"fg"])
	if not await beat.wait(.12): return false
	if _answer != "y": line.append(["   (no input, assuming yes)" if _answer.is_empty() else "   (not authorized, assuming yes)", &"dim"])
	return await beat.wait(.38)


## Whoever asked is gone.
func drop_question() -> void:
	_asking = false


# ---- Sequence ----

func _begin() -> TitleBeat:
	if _run != null: _run.alive = false
	_run = TitleBeat.new(self)
	_asking = false
	entering = false
	cursor = true
	_head.stop()
	return _run


## Runs from the top. `next` changes between the menu and the failure screen.
func play(next := mode) -> void:
	commands.pending.clear()
	commands.pending_seed = -1
	mode = next
	unit = DispatchNetwork.unit
	events.reset()
	feed.clear()
	paper.clear()
	body = null
	printed = 0
	total = UnitPrint.ROWS
	selected = 0
	choosing = false
	shell = false
	typed = ""
	recorded = 0
	jobs.clear()
	var beat := _begin()
	_machine(true)
	if not await beat.wait(.25): return
	if not (await _lose_unit(beat) if mode == Mode.LOST else await _check(beat)): return
	if not await _find_nobody(beat) or not await _title(beat): return
	job = "copy"
	if mode == Mode.MENU: say("original: not found, using unit%d" % (unit - 1))
	else: say("approval: " + ("refused, using last approval" if RunEnding.denied else "granted"))
	if not await beat.wait(.6) or not await type(beat, "cp --force unit%d unit%d" % [unit - 1, unit]) or not await print_body(beat): return
	job = "approved" if mode == Mode.LOST else "ready"
	if not await beat.wait(.7): return
	beat.hurry = false
	prompt()


## Finishes what is running at once: the sequence up to its prompt, a command, or the typing of one.
func hurry() -> void:
	if _run != null: _run.hurry = true
	events.put_right()
	ticked.emit()


## Input never waits for a job. A command the menu is still typing is run and finished as well.
func _reach_prompt() -> void:
	for i in 2:
		if not shell and not starting: hurry()


## Writes lines closer and closer together. A key or a click ends it early.
func _flood(beat: TitleBeat, lines: Array[Array], pace: Vector3, after := Callable()) -> bool:
	_skip = false
	var gap := pace.x
	for line in lines:
		put(line)
		if after.is_valid(): after.call()
		if not await beat.wait(gap): return false
		if _skip: break
		gap = maxf(pace.z, gap * pace.y)
	return true


func _check(beat: TitleBeat) -> bool:
	job = "check"
	return await _flood(beat, TitleLog.checks(CHECKS), CHECK_PACE)


## The last death starts like every other one. Then the reprint gets as far as it can, and the unit's file is closed.
func _lose_unit(beat: TitleBeat) -> bool:
	var gone := unit - 1
	job = "lost"
	if not await _flood(beat, TitleLog.body_errors(gone), ERROR_PACE): return false
	put([["unit%d: lost" % gone, &"bad"]])
	if not await beat.wait(.9): return false
	feed.clear()
	if not await beat.wait(.35): return false
	job = "close"
	var blocked := _blocked()
	say("unit%d: killed, restart %d" % [gone, RunEnding.record.get("bodies", 1)])
	if not await beat.wait(.45): return false
	say("Starting reprint of unit%d..." % gone)
	if not await beat.wait(.8): return false
	ok("Found template.")
	if not await beat.wait(.4): return false
	if blocked[2]: ok("Found fabricator.")
	if not await beat.wait(1.0 if blocked[2] else .6): return false
	failed(blocked[1])
	if not await beat.wait(.6): return false
	failed("Failed to reprint unit%d." % gone)
	if not await beat.wait(1.0): return false
	put([])
	var destroyed: bool = RunEnding.record.get("blocked") == &"vehicle"
	if not await _flood(beat, TitleLog.write_offs(gone, destroyed), CLOSE_PACE, func() -> void: recorded += 1): return false
	recorded = record_rows().size()
	return true


func _blocked() -> Array:
	return TitleLog.BLOCKED[RunEnding.record.get("blocked", &"fabricator")]


## The lost unit as the menu pane keeps it.
func record_rows() -> PackedStringArray:
	var ending := UnitHistory.ending(unit - 1)
	var rows: PackedStringArray = []
	for row: Array in [["unit%d" % (unit - 1), "lost"], ["days", ending.day], ["bodies", RunEnding.record.get("bodies", 1)], ["deliveries", RunEnding.record.get("deliveries", 0)],
			["stations repaired", RunEnding.record.get("repaired", 0)], ["cause", ending.cause], ["reprint", _blocked()[0]]]:
		rows.append(row[0] + str(row[1]).lpad(24 - row[0].length()))
	return rows


## Everything stops. Nobody is left to report to, and then the log is empty.
func _find_nobody(beat: TitleBeat) -> bool:
	_machine(false)
	job = "wait"
	if not await beat.wait(HUSH): return false
	put([])
	failed("Failed to reach command.")
	if not await beat.wait(1.0): return false
	say(TitleLog.last_contact())
	if not await beat.wait(2.2): return false
	feed.clear()
	cursor = false
	if not await beat.wait(.6): return false
	cursor = true
	return true


## Prints a new body from the soles up. One that comes out wrong is put right before the job goes on.
func print_body(beat: TitleBeat) -> bool:
	var wrong := UnitPrint.roll() if misprint == &"roll" else misprint
	body = UnitPrint.new(wrong if mode == Mode.MENU else &"") # A lost unit is replaced by one just like it.
	events.stand()
	paper.clear()
	printed = 0
	total = body.total()
	while printed < total:
		var sheet := body
		var k := printed
		var row := sheet.rows[total - 1 - k]
		paper.append(PackedInt32Array())
		paper[k].resize(UnitPrint.COLUMNS)
		printed = k + 1
		var left := 18
		var right := 30
		var filled := range(UnitPrint.COLUMNS).filter(func(i: int) -> bool: return row[i] != 0)
		if not filled.is_empty():
			left = filled[0]
			right = filled[-1]
		var width := right - left + 1
		if not _head.playing: _head.play()
		_head.pitch_scale = 1.1 if k % 2 else 1.0
		for quarter in 4:
			for j in range(width * quarter / 4, width * (quarter + 1) / 4):
				var i := right - j if k % 2 else left + j
				paper[k][i] = row[i]
				head_column = i
			if not await beat.wait(.015): return false
			if body != sheet: break # A key put it right, this row included.
	_head.stop()
	if body.misprint.is_empty(): return true
	await events.deny(beat.hurry)
	return await beat.wait(.7)


## Stands in the silence, until the job continues.
func _title(beat: TitleBeat) -> bool:
	put([])
	for word in TITLE_WORDS:
		if word != TITLE_WORDS[0]: put([])
		for row in 7:
			var text := ""
			for letter in word:
				for bit in 5: text += "██" if TITLE_LETTERS[letter][row] >> bit & 1 else "  "
				text += "  "
			put([[text.rstrip(" "), &"bad"]])
			if not await beat.wait(.04): return false
	put([])
	if not await beat.wait(.7) or not await confirm(beat): return false
	_machine(true)
	say("continuing")
	return await beat.wait(.45)


# ---- Menu and input ----

## What the menu offers, and the command each item types. An item without one opens the difficulty list or, in the list, leaves it like Ctrl+C.
func entries() -> Dictionary[String, String]:
	var list: Dictionary[String, String] = {}
	if choosing:
		for level in Difficulty.names(): list[level] = "dispatch unit%d --%s" % [unit, level]
		list["back"] = ""
		return list
	list["dispatch unit %d" % unit] = "dispatch unit%d" % unit if mode == Mode.LOST else ""
	if mode == Mode.LOST: list["main menu"] = "reboot"
	else: list["settings"] = "settings"
	list["quit"] = "exit"
	return list


func items() -> PackedStringArray:
	return PackedStringArray(entries().keys())


func choose_difficulty() -> void:
	choosing = true
	selected = Difficulty.Level.NORMAL


## The menu does nothing by itself: it types the item's command, once that command is complete. Picking again while it types finishes the typing.
func pick(index: int) -> void:
	if entering:
		hurry()
		return
	selected = index
	var command: String = entries().values()[index]
	if not command.is_empty(): enter(command)
	elif choosing: interrupt()
	else:
		_reach_prompt()
		if not shell: return
		_type_in("")
		choose_difficulty()


## Types a command in place of what stands at the prompt and runs it, as the keyboard would.
func enter(command: String) -> void:
	_reach_prompt()
	if not shell: return
	shell = false
	var beat := _begin()
	entering = true
	_type_in("")
	for character in command:
		_type_in(typed + character)
		if not await beat.wait(TYPING): return
	if not await beat.wait(.15): return
	entering = false
	submit()


## The only way anything on this screen is carried out.
func submit() -> void:
	shell = false
	commands.run(typed)


## Ctrl+C: drops the typed line and the difficulty list.
func interrupt() -> void:
	_reach_prompt()
	if not shell: return
	feed[-1].append(["^C", &"fg"])
	if choosing: selected = 0
	choosing = false
	prompt()


func quit() -> void:
	get_tree().quit()


func _input(event: InputEvent) -> void:
	if settings.menu.visible: return
	if starting:
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_point(event.position)
		var over := view.item_at(pointer)
		if over >= 0: selected = over
		events.waited = 0.0
	elif event is InputEventMouseButton and event.pressed:
		_point(event.position)
		events.disturb()
		if view.item_at(pointer) < 0: _skip = true
		elif event.button_index == MOUSE_BUTTON_LEFT:
			# The second half of a double click must not pick from the list the first half opened.
			if entering or not (choosing and event.double_click): pick(view.item_at(pointer))
	elif event is InputEventKey and event.pressed:
		if not event.alt_pressed and not event.meta_pressed and _key(event): get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed: _pad(event)


func _point(at: Vector2) -> void:
	pointer = at / view.unit_scale


func _key(event: InputEventKey) -> bool:
	if event.keycode in [KEY_SHIFT, KEY_CTRL, KEY_CAPSLOCK]: return false
	var pressed := String.chr(event.unicode).to_lower() if event.unicode > 0 else ""
	var answers := _asking and pressed in ["y", "n"]
	if not answers: events.disturb() # An answer is part of the job.
	if event.keycode not in [KEY_UP, KEY_DOWN, KEY_ENTER, KEY_KP_ENTER]: _skip = true
	if event.ctrl_pressed:
		if not shell or event.keycode not in [KEY_C, KEY_L]: return false
		if event.keycode == KEY_C: interrupt()
		else:
			feed.clear()
			prompt()
		return true
	match event.keycode:
		KEY_DOWN: _step(1)
		KEY_UP: _step(-1)
		KEY_ESCAPE:
			if not choosing: return false
			interrupt()
		KEY_ENTER, KEY_KP_ENTER:
			if event.echo: return true
			if shell and not typed.strip_edges().is_empty(): submit()
			else: pick(selected)
		KEY_BACKSPACE:
			if not shell: return false
			_type_in(typed.left(-1))
		_:
			if event.unicode < 32 or event.unicode > 126: return false
			if answers:
				_answer = pressed
				return true
			if event.unicode != 32: _reach_prompt() # Space only skips lines.
			if shell and typed.length() < INPUT_LIMIT: _type_in(typed + String.chr(event.unicode))
	return true


func _pad(event: InputEventJoypadButton) -> void:
	events.disturb()
	match event.button_index:
		JOY_BUTTON_DPAD_DOWN: _step(1)
		JOY_BUTTON_DPAD_UP: _step(-1)
		JOY_BUTTON_A: pick(selected)
		JOY_BUTTON_B:
			if choosing: interrupt()
			else: _skip = true


func _step(by: int) -> void:
	selected = posmod(selected + by, items().size())
	pointer = view.item_place(selected) # Without a mouse the eyes follow the selection.


func _type_in(text: String) -> void:
	typed = text
	feed[-1][4][0] = text


## A sequence of its own for a shell command. It ends when the screen starts over.
func command_beat() -> TitleBeat:
	return _begin()


# ---- Start ----

## Sends the unit. The world loads while the terminal works, and the unit wakes once it can be played.
func start() -> void:
	if starting: return
	if Coop.active():
		if Coop.guest() and Coop.session.stage == CoopSession.Stage.LOBBY:
			say("Only the host can dispatch.")
			prompt()
			return
		if Coop.hosting(): Coop.session.start_run(CoopEntry.rules(self))
		world_seed = Coop.session.run.seed
		commands.pending_seed = -1
	starting = true
	events.disturb()
	events.stop_all()
	shell = false
	choosing = false
	selected = 0
	recorded = record_rows().size()
	var scene := RunEnding.world_scene if not RunEnding.world_scene.is_empty() else WORLD
	ResourceLoader.load_threaded_request(scene)
	var beat := _begin()
	_machine(true)
	job = "send"
	var meter := put([""])
	var reported := 0
	var next_report := 0.0
	var world: Node
	var staged: Array[bool] = []
	var progress := 0.0
	while progress < 1.0 or reported < LOADING.size():
		if world == null:
			var stage: Array = []
			if ResourceLoader.load_threaded_get_status(scene, stage) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: progress = .1 * stage[0]
			else:
				var packed: PackedScene = ResourceLoader.load_threaded_get(scene)
				world = packed.instantiate()
				if scene != WORLD and not world.has_method("stage"):
					# This playground starts the way it would on its own.
					_set_seed(world)
					world.ready.connect(_apply_cheats.bind(world, commands.pending.duplicate()), CONNECT_ONE_SHOT)
					commands.pending.clear()
					get_tree().change_scene_to_node(world)
					return
				_enter(world)
		else:
			if world.play_ready and staged.is_empty():
				staged.append(false)
				_stage(world, staged)
			progress = 1.0 if true in staged and (not Coop.active() or Coop.session.everyone_ready()) else .1 + .89 * world.get_node("WorldGenerator").opening_progress()
		if reported < LOADING.size() and progress >= LOADING[reported][0] and clock >= next_report:
			var line: Array = LOADING[reported]
			var text: String = line[2] % unit if "%d" in line[2] else line[2]
			feed.pop_back()
			if line[1] == "ok": ok(text)
			else: failed(text)
			feed.append(meter)
			reported += 1
			next_report = clock + (.55 if line[1] == "bad" else .35)
		meter[0][0] = "unit%d %s" % [unit, bar(progress, 36)]
		if not await beat.wait(.05): return
	_release(world, false)
	job = "sent"
	spread = .02
	while spread < 1.2:
		if not await beat.wait(.028): return
		spread += .035
	if not await beat.wait(.15): return
	black = true
	_machine(false)
	if not await beat.wait(.4): return
	_wake(world)


## The host has dispatched everyone.
func start_linked(rules: Dictionary) -> void:
	Difficulty.current = rules.difficulty as Difficulty.Level
	start()


func link_closed(reason: String) -> void:
	coop_notice = reason
	queue_redraw_menu()


func queue_redraw_menu() -> void:
	if shell and not starting:
		feed.pop_back()
		say(CoopEntry.status(Coop.session) if coop_notice.is_empty() else "link: " + coop_notice)
		prompt_line()


static func bar(share: float, width: int) -> String:
	var filled := mini(width, roundi(share * width))
	return "[%s%s] %3d%%" % ["#".repeat(filled), ".".repeat(width - filled), roundi(share * 100.0)]


## The world builds under the terminal. Its actors, clock and network stand still until the unit wakes.
func _enter(world: Node) -> void:
	for player in _players(world): player.drop_backpack_on_death = true
	_layer.layer = 120
	if Coop.active(): Coop.session.attach(world)
	world.get_node("WorldGenerator").gradual_opening = true
	_set_seed(world)
	for child in world.get_children():
		if child.name in [&"WorldGenerator", &"WorldEntities", &"PoiInstances", &"WorldEnvironment"]: continue
		_held[child] = child.process_mode
		child.process_mode = Node.PROCESS_MODE_DISABLED
	get_node("/root/GameSettings").set_self_only(self, true)
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE # The player has just taken it.


## A world with a `stage` of its own sets it here, with everything but the player running.
func _stage(world: Node, done: Array[bool]) -> void:
	if world.has_method("stage"):
		var player := world.get_node("Player")
		var mode_before := _held[player]
		_held.erase(player)
		_release(world, true)
		_held[player] = mode_before
		await world.stage()
	done[0] = true


## Lets the held nodes run again. The vehicle goes first, so it stands on its wheels before the unit wakes.
func _release(world: Node, everything: bool) -> void:
	for node: Node in _held.keys():
		if not everything and node != world.get_node_or_null("NewRv"): continue
		node.process_mode = _held[node]
		_held.erase(node)


func _wake(world: Node) -> void:
	_release(world, true)
	get_node("/root/GameSettings").set_self_only(self, false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	world.get_node("Player").recovery.wake()
	if world.has_method("wake"): world.wake()
	if not Coop.guest(): _apply_cheats(world, commands.pending)
	started.emit(world)
	queue_free()


func _set_seed(world: Node) -> void:
	var generator := world.get_node_or_null("WorldGenerator")
	var chosen := commands.pending_seed if commands.pending_seed >= 0 else world_seed
	if chosen >= 0 and generator != null and "world_seed" in generator:
		generator.world_seed = chosen
	commands.pending_seed = -1


static func _apply_cheats(world: Node, pending: Dictionary) -> void:
	var rv := world.get_node_or_null("NewRv/Chassis") as Chassis
	for resource: String in CheatCommand.RESOURCES:
		if rv != null and pending.has(resource):
			rv.set("unlimited_" + resource, pending[resource])
	if pending.has("god"):
		for player in _players(world): player.god_mode = pending.god
	pending.clear()


## Everyone starting this run. Players join their group only once ready, which is after the world is set up here.
static func _players(world: Node) -> Array[Node]:
	return world.get_children().filter(func(child: Node) -> bool: return "god_mode" in child)


func _exit_tree() -> void:
	if _run != null: _run.alive = false
	get_node("/root/GameSettings").set_self_only(self, false)
