class_name TitleScreen
extends Node
## The main menu, and after a lost run the failure screen: a terminal that prints the next unit.
## No world exists behind it. Starting a unit loads one while the terminal keeps working on top.
## This node owns the sequence, the menu, the input and the start. The shell's answers, the rare
## events and the drawing are in their own scripts.

signal ticked ## Once per frame, after the clock moved. Every sequence waits on it.
signal started(world: Node) ## The unit is awake in its world and this screen is gone.

enum Mode { MENU, LOST }
const WORLD := "res://world/main_world.tscn"
const PROMPT := 1.5 ## Seconds a question waits for an answer.
const TYPING := .028
const TITLE_HOLD := 1.0 ## Least time the title shows when the player starts before it appeared.
const TITLE_WORDS: Array[String] = ["FATAL", "COPY", "ERROR"]
const TITLE_LETTERS := {"F": [31, 1, 1, 15, 1, 1, 1], "A": [14, 17, 17, 31, 17, 17, 17], "T": [31, 4, 4, 4, 4, 4, 4],
	"L": [1, 1, 1, 1, 1, 1, 31], "C": [14, 17, 1, 1, 1, 17, 14], "O": [14, 17, 17, 17, 17, 17, 14], "P": [15, 17, 17, 15, 1, 1, 1],
	"Y": [17, 17, 10, 4, 4, 4, 4], "E": [31, 1, 1, 15, 1, 1, 31], "R": [15, 17, 17, 15, 5, 9, 17]}
const INPUT_LIMIT := 36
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
var cursor := true
var selected := 0
var choosing := false ## The difficulty list replaces the menu.
var pointer := Vector2(300, 300) ## What the eyes follow, in the view's units.
var spread := 0.0 ## Characters covering the screen at the end of the start.
var black := false
var starting := false
var events: TitleEvents
var commands: TitleShell
var view: TitleView
var settings: Node
var _run: TitleBeat
var title_line := -1 ## Where the finished title starts in the feed.
var _asking := false
var _answer := ""
var _layer := CanvasLayer.new()
var _hum := AudioStreamPlayer.new()
var _tick := AudioStreamPlayer.new()
var _head := AudioStreamPlayer.new()
var _last_tick := 0.0
var _held: Dictionary[Node, Node.ProcessMode] = {}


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
	play()


func _process(delta: float) -> void:
	clock += delta
	ticked.emit()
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
	if feed.size() > FEED_KEPT:
		feed.pop_front()
		title_line -= 1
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
	return put(["[", ["  OK  ", &"ok"], "] " + text])


func failed(text: String) -> Array:
	return put(["[", ["FAILED", &"bad"], "] " + text])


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
	_head.stop()
	return _run


## Runs from the top. `next` changes between the menu and the failure screen.
func play(next := mode) -> void:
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
	title_line = -1
	job = "wait" if mode == Mode.LOST else "copy"
	var beat := _begin()
	_machine(true)
	if not await beat.wait(.25): return
	if not (await _fail_reprint(beat) if mode == Mode.LOST else await _copy(beat)): return
	if not await beat.wait(.5) or not await _title(beat): return
	job = "approved" if mode == Mode.LOST else "ready"
	if not await beat.wait(.7): return
	beat.hurry = false
	prompt()


## Skips what is left of the sequence, up to the prompt.
func hurry() -> void:
	if _run != null: _run.hurry = true
	events.put_right()


func _copy(beat: TitleBeat) -> bool:
	ok("Started dispatch.")
	if not await beat.wait(.35): return false
	for check: Array in [["Failed to receive orders from command.", "Using last order."], ["Failed to reach delivery address.", "Using last address."],
			["Failed to find original body.", "Using unit %d." % (unit - 1)]]:
		failed(check[0])
		if not await beat.wait(.65): return false
		ok(check[1])
		if not await beat.wait(.45): return false
	put([])
	if not await type(beat, "cp --force unit%d unit%d" % [unit - 1, unit]): return false
	if not await print_body(beat): return false
	say(_epitaph())
	return await beat.wait(.3) and await confirm(beat)


func _fail_reprint(beat: TitleBeat) -> bool:
	say("unit%d: connection lost" % (unit - 1))
	if not await beat.wait(.9): return false
	say(_epitaph())
	if not await beat.wait(.9): return false
	if RunEnding.denied:
		failed("Failed to get reprint approval.")
		if not await beat.wait(.65): return false
		ok("Using last approval.")
	else: ok("Approved reprint.")
	if not await beat.wait(.6): return false
	put([])
	if not await type(beat, "cp --force unit%d unit%d" % [unit - 1, unit]): return false
	for i in 3:
		warn("cp: fabricator: No such device")
		if not await beat.wait(.5): return false
		say("Retrying (%d/3)..." % (i + 1))
		if not await beat.wait(.7): return false
	warn("cp: nothing to print with")
	if not await beat.wait(.15) or not await confirm(beat): return false
	_head.play()
	for k in total:
		printed = k + 1
		head_column = UnitPrint.COLUMNS - 1 if k % 2 else 0
		if not await beat.wait(.026): return false
	_head.stop()
	return true


func _epitaph() -> String:
	var ending := UnitHistory.ending(unit - 1)
	return "unit%d: killed by %s, day %d" % [unit - 1, ending.cause, ending.day]


## Prints a new body from the soles up. One that comes out wrong is put right before the job goes on.
func print_body(beat: TitleBeat) -> bool:
	body = UnitPrint.new(UnitPrint.roll() if misprint == &"roll" else misprint)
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


## Everything goes silent for the title, until the job continues.
func _title(beat: TitleBeat, brief := false) -> bool:
	_machine(false)
	put([])
	title_line = -1
	var first := feed.size()
	for word in TITLE_WORDS:
		if word != TITLE_WORDS[0]: put([])
		for row in 7:
			var text := ""
			for letter in word:
				for bit in 5: text += "██" if TITLE_LETTERS[letter][row] >> bit & 1 else "  "
				text += "  "
			put([[text.rstrip(" "), &"bad"]])
			if not await beat.wait(.014 if brief else .04): return false
	title_line = first
	put([])
	if brief: return true
	if not await confirm(beat): return false
	say("continuing")
	_machine(true)
	return true


func title_shown() -> bool:
	return title_line >= 0 and feed.size() - title_line < view.lines


# ---- Menu and input ----

func items() -> PackedStringArray:
	if choosing: return Difficulty.names() + PackedStringArray(["back"])
	var dispatch := "dispatch unit %d" % unit
	return [dispatch, "main menu", "quit"] if mode == Mode.LOST else [dispatch, "settings", "quit"]


func choose_difficulty() -> void:
	choosing = true
	selected = Difficulty.Level.NORMAL


func pick(index: int) -> void:
	selected = index
	if choosing:
		if index < Difficulty.Level.size():
			Difficulty.current = index as Difficulty.Level
			start()
		else: _leave_list()
		return
	match items()[index]:
		"settings": settings.open()
		"main menu": play(Mode.MENU)
		"quit": quit()
		_:
			if mode == Mode.LOST: start() # The next unit goes out on the same difficulty.
			else: choose_difficulty()


func _leave_list() -> void:
	choosing = false
	selected = 0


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
		if event.button_index == MOUSE_BUTTON_LEFT and view.item_at(pointer) >= 0: pick(view.item_at(pointer))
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
	if event.ctrl_pressed:
		if not shell or event.keycode not in [KEY_C, KEY_L]: return false
		if event.keycode == KEY_C: feed[-1].append(["^C", &"fg"])
		else: clear()
		prompt()
		return true
	match event.keycode:
		KEY_DOWN: _step(1)
		KEY_UP: _step(-1)
		KEY_ESCAPE:
			if not choosing: return false
			_leave_list()
		KEY_ENTER, KEY_KP_ENTER:
			if event.echo: return true
			if shell and not typed.strip_edges().is_empty():
				shell = false
				commands.run(typed)
			else: pick(selected)
		KEY_BACKSPACE:
			if not shell: return false
			_type_in(typed.left(-1))
		_:
			if event.unicode < 32 or event.unicode > 126: return false
			if answers: _answer = pressed
			elif shell and typed.length() < INPUT_LIMIT: _type_in(typed + String.chr(event.unicode))
	return true


func _pad(event: InputEventJoypadButton) -> void:
	events.disturb()
	match event.button_index:
		JOY_BUTTON_DPAD_DOWN: _step(1)
		JOY_BUTTON_DPAD_UP: _step(-1)
		JOY_BUTTON_A: pick(selected)
		JOY_BUTTON_B:
			if choosing: _leave_list()


func _step(by: int) -> void:
	selected = posmod(selected + by, items().size())
	pointer = view.item_place(selected) # Without a mouse the eyes follow the selection.


func _type_in(text: String) -> void:
	typed = text
	feed[-1][4][0] = text


func clear() -> void:
	feed.clear()
	title_line = -1


## A sequence of its own for a shell command. It ends when the screen starts over.
func command_beat() -> TitleBeat:
	return _begin()


# ---- Start ----

## Sends the unit. The world loads while the terminal works, and the unit wakes once it can be played.
func start() -> void:
	if starting: return
	starting = true
	events.disturb()
	events.stop_all()
	shell = false
	choosing = false
	selected = 0
	var scene := RunEnding.world_scene if not RunEnding.world_scene.is_empty() else WORLD
	ResourceLoader.load_threaded_request(scene)
	var beat := _begin()
	if not title_shown():
		job = "copy"
		if not await _title(beat, true) or not await beat.wait(TITLE_HOLD): return
	_machine(true)
	job = "send"
	if not await type(beat, "dispatch unit%d" % unit): return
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
					world.free()
					get_tree().change_scene_to_packed(packed)
					return
				_enter(world)
		else:
			if world.play_ready and staged.is_empty():
				staged.append(false)
				_stage(world, staged)
			progress = 1.0 if true in staged else .1 + .89 * world.get_node("WorldGenerator").opening_progress()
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


static func bar(share: float, width: int) -> String:
	var filled := mini(width, roundi(share * width))
	return "[%s%s] %3d%%" % ["#".repeat(filled), ".".repeat(width - filled), roundi(share * 100.0)]


## The world builds under the terminal. Its actors, clock and network stand still until the unit wakes.
func _enter(world: Node) -> void:
	_layer.layer = 120
	world.get_node("WorldGenerator").gradual_opening = true
	if world_seed >= 0: world.get_node("WorldGenerator").world_seed = world_seed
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
	started.emit(world)
	queue_free()


func _exit_tree() -> void:
	if _run != null: _run.alive = false
	get_node("/root/GameSettings").set_self_only(self, false)
