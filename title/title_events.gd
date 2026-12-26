class_name TitleEvents
extends RefCounted
## What is wrong with the printed body: small things nobody reports when nobody is typing, once per launch
## at most one of four rare events, and now and then a body that is printed wrong. Any key or click ends
## each of them and leaves the screen as it should be.

enum Lid { OPEN, HALF, SHUT }
const RARE: Array[StringName] = [&"gone", &"face", &"neck", &"typing"]
const SMALL: Array[StringName] = [&"tilt", &"eyes", &"closer"]
const FIRST_WAIT := 60.0 ## Idle seconds before the minutes that may bring a rare event start to count.
const MINUTE := 60.0
const CHANCE := .15 ## For each of those minutes.
const SMALL_GAP := Vector2(9.0, 22.0)
const CREEP_CHANCE := .05 ## A step closer on a key press or click.
const TILT := 30.0
const PARTS: Array[String] = ["hand_l/nail", "eyelid_left", "jaw/tooth12", "spine/disc4", "rib_left_07", "skin/back_3", "ear_l/canal",
	"foot/heel_r", "toe_5/joint", "heart/valve", "lung_left_2", "kidney_left"]

static var spent := false ## One rare event per launch.
var rare := &"" ## The one running, or empty.
var absent := false ## The body has left its pane.
var watching := false ## The body keeps its eyes open until the unit is sent.
var hole := 0 ## Size of the gap in the log, 1 to 4.
var lean := 0.0 ## Angle of its head.
var found := false ## The search has printed its result.
var looking := false
var fingers := PackedFloat32Array() ## How far each one has come round the border.
var face_at := INF ## Left edge distance of the face from the body pane's border.
var extra_neck := 0
var hanging := 0
var near := 0 ## Columns it stands closer to the border.
var tilt := 0.0
var glance := false ## The eyes are open for a moment.
var lid := Lid.OPEN
var waited := 0.0
var _small := false
var _last_small := &""
var _until_small := 0.0
var _screen: TitleScreen
var _beat: TitleBeat
var _saved: Array[Array] = []
var _saved_job := ""
var _saved_title := -1
var _denying := false ## The log says that a wrong body is right.


func _init(screen: TitleScreen) -> void:
	_screen = screen
	_until_small = randf_range(SMALL_GAP.x, SMALL_GAP.y)


func reset() -> void:
	stop_all()
	watching = false
	near = 0
	waited = 0.0


## A new body stands where the first one did.
func stand() -> void:
	near = 0
	tilt = 0.0


func stop_all() -> void:
	put_right()
	_end_rare()
	_end_small()


## A key or a click.
func disturb() -> void:
	waited = 0.0
	stop_all()
	if _screen.shell and _screen.mode == TitleScreen.Mode.MENU and randf() < CREEP_CHANCE: _step_closer()


func idle(delta: float) -> void:
	if not _screen.shell or _screen.mode != TitleScreen.Mode.MENU or _screen.settings.menu.visible or not rare.is_empty():
		waited = 0.0
		return
	var minutes := floori((waited - FIRST_WAIT) / MINUTE)
	waited += delta
	if not spent and waited >= FIRST_WAIT + MINUTE and floori((waited - FIRST_WAIT) / MINUTE) > minutes and randf() < CHANCE:
		play_rare(RARE.pick_random())
		return
	if _small: return
	_until_small -= delta
	if _until_small > 0.0: return
	play_small(SMALL.filter(func(kind: StringName) -> bool: return kind != _last_small and not (watching and kind == &"eyes")).pick_random())


## Columns from the pane's edge to the body: it cannot come closer than this.
func reach() -> int:
	var margin := UnitPrint.COLUMNS
	for row in _screen.body.rows:
		for i in margin:
			if row[i] != 0:
				margin = i
				break
	return mini(6, margin + 1)


func at_border() -> bool:
	return _screen.body != null and near >= reach()


func _step_closer() -> void:
	if near >= reach(): return
	near += 1
	if at_border(): _pose(0.0)


func _pose(angle: float) -> void:
	tilt = angle
	var rows := _screen.body.render(angle, at_border())
	rows.reverse()
	_screen.paper = rows


# ---- Small things ----

func play_small(kind: StringName) -> void:
	if not _screen.shell or not rare.is_empty() or _screen.body == null or _screen.mode != TitleScreen.Mode.MENU: return
	_end_small()
	_small = true
	_last_small = kind
	_beat = TitleBeat.new(_screen)
	var beat := _beat
	match kind:
		&"closer": _step_closer()
		&"eyes":
			glance = true
			if not await beat.wait(.9) or not await _blink(beat) or not await beat.wait(.48): return
			for step: Array in [[Lid.HALF, .13], [Lid.SHUT, .2]]:
				lid = step[0]
				if not await beat.wait(step[1]): return
			glance = false
			if not await beat.wait(.3): return
		&"tilt":
			var side: float = [-TILT, TILT].pick_random()
			for i in 16:
				_pose(lerpf(0.0, side, smoothstep(0.0, 1.0, (i + 1) / 16.0)))
				if not await beat.wait(.05): return
			if not await beat.wait(1.3): return
			_pose(0.0) # Back at once, not the way it came.
			if not await beat.wait(.3): return
	_end_small()


func _end_small() -> void:
	if not _small: return
	_beat.alive = false
	_small = false
	glance = false
	lid = Lid.OPEN
	_until_small = randf_range(SMALL_GAP.x, SMALL_GAP.y)
	if tilt != 0.0: _pose(0.0)


func _blink(beat: TitleBeat) -> bool:
	for step: Array in [[Lid.HALF, .06], [Lid.SHUT, .1], [Lid.HALF, .06], [Lid.OPEN, 0.0]]:
		lid = step[0]
		if not await beat.wait(step[1]): return false
	return true


# ---- A wrong body ----

## The job finds nothing wrong with it. It looks back, except on its hands, and then it never was wrong.
func deny(hurried := false) -> void:
	_saved = _screen.feed.duplicate()
	_saved_title = _screen.title_line
	_denying = true
	_beat = TitleBeat.new(_screen)
	_beat.hurry = hurried
	if await _deny(_beat): put_right()


func _deny(beat: TitleBeat) -> bool:
	if not await beat.wait(.5): return false
	_screen.warn("cp: no errors found")
	if not await beat.wait(.15) or not await _screen.confirm(beat, "Accept anyway?"): return false
	if _screen.body.misprint == &"handstand": return await beat.wait(5.0)
	if not await beat.wait(2.2): return false
	lid = Lid.HALF
	glance = true
	if not await beat.wait(.09): return false
	lid = Lid.OPEN
	if not await beat.wait(2.6) or not await _blink(beat) or not await beat.wait(2.6): return false
	for step: Array in [[Lid.HALF, .45], [Lid.SHUT, 1.0]]:
		lid = step[0]
		if not await beat.wait(step[1]): return false
	return true


## The body is the usual one at once, as far as it is printed, and the log never mentioned it.
func put_right() -> void:
	if _screen.body == null or _screen.body.misprint.is_empty(): return
	var complete := _screen.printed >= _screen.total
	_screen.body = UnitPrint.new()
	_screen.total = _screen.body.total()
	_screen.printed = _screen.total if complete else mini(_screen.printed, _screen.total)
	var rows := _screen.body.rows.duplicate()
	rows.reverse()
	_screen.paper = rows.slice(0, _screen.printed)
	if not _denying: return
	_denying = false
	_beat.alive = false
	glance = false
	lid = Lid.OPEN
	_screen.drop_question()
	_screen.feed = _saved
	_screen.title_line = _saved_title


# ---- Rare events ----

func play_rare(kind: StringName) -> void:
	if not _screen.shell or _screen.body == null: return
	stop_all()
	spent = true
	rare = kind
	_saved = _screen.feed.duplicate()
	_saved_job = _screen.job
	_saved_title = _screen.title_line
	_beat = TitleBeat.new(_screen)
	var finished := false
	match kind:
		&"gone": finished = await _gone(_beat)
		&"face": finished = await _face(_beat)
		&"neck": finished = await _neck(_beat)
		&"typing": finished = await _typing(_beat)
	if not finished: return
	_end_rare()
	watching = true


## Back to exactly what was there, the typed line included.
func _end_rare() -> void:
	if rare.is_empty(): return
	_beat.alive = false
	rare = &""
	absent = false
	watching = false
	hole = 0
	lean = 0.0
	found = false
	looking = false
	fingers.clear()
	face_at = INF
	extra_neck = 0
	hanging = 0
	_screen.feed = _saved
	_screen.job = _saved_job
	_screen.title_line = _saved_title


func _leave(beat: TitleBeat) -> bool:
	absent = true
	_screen.job = "?"
	if not await beat.wait(1.8): return false
	_screen.feed.pop_back()
	_screen.warn("ls: cannot access 'unit%d': No such file or directory" % _screen.unit)
	return true


## It is gone. The search for it floods the log, and a gap in the text comes closer whenever it stalls.
func _gone(beat: TitleBeat) -> bool:
	if not await _leave(beat) or not await beat.wait(2.2): return false
	var line := _screen.prompt_line()
	if not await beat.wait(.7): return false
	for character in "find / -name unit%d" % _screen.unit:
		line[4][0] += character
		if not await beat.wait(.045): return false
	if not await beat.wait(.7): return false
	var listed := 0
	# Lines, seconds between them at the start and the end, the gap before them and the stall after.
	for burst: Array in [[44, .03, .03, 0, 0.0], [60, .034, .034, 1, .9], [46, .034, .034, 2, 1.1], [34, .034, .034, 3, 1.5], [26, .034, .26, 4, 2.3]]:
		hole = burst[3]
		for i: int in burst[0]:
			var from := maxi(10, _screen.unit - 1 - listed / PARTS.size())
			var text := "find: '/srv/unit%d/%s': No such file or directory" % [from, PARTS[listed * 7 % PARTS.size()]]
			listed += 1
			_screen.say(text.left(_screen.view.feed_columns))
			if not await beat.wait(lerpf(burst[1], burst[2], float(i) / burst[0])): return false
		if not await beat.wait(burst[4]): return false
	looking = true
	if not await beat.wait(2.6): return false
	for i in 30:
		lean = (i + 1) * .0085
		if not await beat.wait(.08): return false
	if not await beat.wait(1.5): return false
	found = true
	_screen.say("/dev/tty1/unit%d" % _screen.unit)
	return await beat.wait(2.4)


## It looks out from behind the border, a face with nothing below the eyes.
func _face(beat: TitleBeat) -> bool:
	if not await _leave(beat) or not await beat.wait(2.6): return false
	fingers.resize(4)
	for i in 4:
		for length in range(20, 121, 25):
			fingers[i] = length
			if not await beat.wait(.024): return false
		if not await beat.wait(.23): return false
	if not await beat.wait(1.3): return false
	face_at = -261.0
	while face_at < 199.0:
		if not await beat.wait(.042): return false
		face_at += 9.0
	if not await beat.wait(1.4): return false
	looking = true
	return await beat.wait(4.2)


## The neck goes on printing, out of the top of its pane and down behind the menu.
func _neck(beat: TitleBeat) -> bool:
	_screen.feed.pop_back()
	_screen.warn("cp: neck: still printing")
	if not await beat.wait(.9): return false
	watching = true
	for i in _screen.view.lines + 1:
		extra_neck = i + 1
		if not await beat.wait(maxf(.045, .21 - i * .009)): return false
	if not await beat.wait(1.5): return false
	for i in 40:
		hanging = i + 1
		if not await beat.wait(.075): return false
	if not await beat.wait(.9): return false
	looking = true
	return await beat.wait(4.2)


## Someone else has the keyboard.
func _typing(beat: TitleBeat) -> bool:
	watching = true
	if not await beat.wait(1.2): return false
	_screen.feed.pop_back()
	for step: Array in [[1.1, "hello", "hello"], [.9, "is anyone there", "is"], [1.3, "who", ""]]:
		var line := _screen.put([["unit%d" % _screen.unit, &"bad"], ":", ["~", &"path"], "$ ", ""])
		if not await beat.wait(step[0]): return false
		for character: String in step[1]:
			line[4][0] += character
			if not await beat.wait(randf_range(.17, .34)): return false
		if not await beat.wait(.6): return false
		if not step[2].is_empty(): _screen.say(step[2] + ": command not found")
	for i in 14:
		_screen.say("unit%d   tty1%s" % [_screen.unit - i, "" if i == 0 else "   lost"])
		if not await beat.wait(.42 if i < 3 else .09): return false
	if not await beat.wait(1.1): return false
	for i in 9:
		var line := _screen.put(["Continue? [Y/n] "])
		if not await beat.wait(1.5 if i == 0 else maxf(.06, .42 - i * .06)): return false
		line.append(["n", &"bad"])
		if not await beat.wait(maxf(.04, .26 - i * .04)): return false
		line.append(["   (not authorized, assuming yes)", &"dim"])
		if not await beat.wait(maxf(.04, .5 - i * .08)): return false
	return await beat.wait(.9)
