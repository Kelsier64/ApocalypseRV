class_name DeathLog
extends RefCounted
## One death as the dispatch computer's console prints it: a first error, a flood of them, a cleared
## screen, then the verdict in banner letters. Colors follow journalctl on the Linux console palette.

const COLORS: Dictionary[StringName, Color] = {&"fg": Color("aaaaaa"), &"hi": Color.WHITE, &"ok": Color("55ff55"), &"warn": Color("ffff55"), &"bad": Color("ff5555")}
const APPROVED: Array[String] = ["REPRINT", "APPROVED"]
const DENIED: Array[String] = ["REPRINT", "DENIED"]
const DENIED_SECONDS := 2.4 ## Added when the reprint is denied and the fabricator goes ahead anyway.
const FIRST_GAP := .36 ## Seconds from the first error to the second; each later gap is shorter.
const GAP_SHRINK := .79
const FASTEST_GAP := .011
const FLOOD_STEP := .0085
const CALM_STEP := .07
const BANNER_STEP := .018
const FLOOD_LINES := 80
const WAITS: Array[String] = ["1min 30s", "9h 12min", "23h 59min"] ## The fabricator that takes a day to answer.
const WAIT_STEP := .8
const TAGGED_WAVES: Array[int] = [3, 4, 5]
const PLAIN_WAVES: Array[int] = [0, 1, 2, 6, 7, 8]
const SHORT_WAVES: Array[int] = [0, 1, 3, 4, 5, 7] ## Those that still read in the title's narrow log.
const LETTERS: Dictionary[String, String] = {
	"A": ".###.|#...#|#...#|#####|#...#|#...#|#...#",
	"D": "####.|#...#|#...#|#...#|#...#|#...#|####.", "E": "#####|#....|#....|####.|#....|#....|#####",
	"I": "#####|..#..|..#..|..#..|..#..|..#..|#####",
	"N": "#...#|##..#|##..#|#.#.#|#..##|#..##|#...#",
	"O": ".###.|#...#|#...#|#...#|#...#|#...#|.###.", "P": "####.|#...#|#...#|####.|#....|#....|#....",
	"R": "####.|#...#|#...#|####.|#.#..|#..#.|#...#", "T": "#####|..#..|..#..|..#..|..#..|..#..|..#..",
	"V": "#...#|#...#|#...#|#...#|#...#|.#.#.|..#.."}

class Line:
	var at := 0.0 ## Seconds into the log.
	var parts: Array[Array] = [] ## Text and color name of each piece.
	var wipes := false ## The screen is cleared before this line.
	var banner := "" ## The word this row completes.

var lines: Array[Line] = []
var length := 0.0 ## Seconds until the screen is cut.
var unit := 0
var _at := 0.0
var _wipe := false
var _uptime := Time.get_ticks_msec() / 1000.0
var _rng := RandomNumberGenerator.new()


## The supervisor files the loss and approves the next body. "remark" is a line from whatever killed the unit.
## "day_late" keeps the approved body waiting a day for the fabricator. "denied" is the verdict under a strike:
## the supervisor's link to the fabricator is broken, so it can refuse the body but not stop it.
static func reprint(lost: int, next: int, restarts: int, seconds: float, remark := "", remark_hold := 0.0, day_late := false, denied := false) -> DeathLog:
	var log_ := DeathLog.new(lost)
	log_._collapse(log_._body_errors(), FLOOD_LINES)
	log_._request(next, restarts, denied)
	if not day_late and not denied: log_._find_fabricator(next)
	if not remark.is_empty(): log_._kernel("dispatch[1]: " + remark, remark_hold, &"hi")
	if denied: log_._deny(next, 1.5)
	else: log_._approve(next, 1.2)
	if day_late:
		log_._wait_a_day()
	if day_late or denied: log_._find_fabricator(next)
	log_._tag("  OK  ", &"ok", "Started", "reprint@%d.service" % next, "Reprint Unit %d" % next)
	log_.length = seconds + remark_hold + (WAITS.size() * WAIT_STEP if day_late else 0.0) + (DENIED_SECONDS if denied else 0.0)
	return log_


func _init(lost_unit := 0) -> void:
	unit = lost_unit
	_at = .3


## Lines on the screen at a moment, oldest first.
func visible_lines(at: float) -> Array[Line]:
	var shown: Array[Line] = []
	for line in lines:
		if line.at > at: break
		if line.wipes: shown.clear()
		shown.append(line)
	return shown


func _put(parts: Array[Array], gap := 0.0) -> Line:
	var line := Line.new()
	line.at = _at
	line.parts = parts
	line.wipes = _wipe
	_wipe = false
	lines.append(line)
	_at += gap
	return line


func _blank(gap := 0.0) -> void:
	_put([], gap)


func _kernel(text: String, gap := 0.0, color := &"fg") -> void:
	var now := _uptime + _at
	_put([["[%5d.%06d] " % [int(now), int(fmod(now, 1.0) * 1e6)], &"fg"], [text, color]], gap)


func _tag(tag: String, color: StringName, verb: String, subject: String, about: String, gap := 0.0) -> void:
	_put([["[", &"fg"], [tag, color], ["] " + verb + " ", &"fg"], [subject, &"hi"], [" - " + about + ".", &"fg"]], gap)


## Letters of "#", two characters to a dot, as banner(1) would print them.
func _banner(words: Array[String], color: StringName, hold: float) -> void:
	for word in words:
		var last: Line
		for row in 7:
			var text := " "
			for letter in word:
				for dot in LETTERS[letter].get_slice("|", row): text += "##" if dot == "#" else "  "
				text += "  "
			last = _put([[text.rstrip(" "), color]], BANNER_STEP)
		last.banner = word
		_blank(BANNER_STEP)
	_at += hold


static func _error(text: String, color := &"bad") -> Dictionary:
	return {"text": text, "color": color}


static func _failed(subject: String, about: String) -> Dictionary:
	return {"tag": "FAILED", "color": &"bad", "verb": "Failed to restart", "subject": subject, "about": about}


static func _depend(subject: String, about: String) -> Dictionary:
	return {"tag": "DEPEND", "color": &"warn", "verb": "Dependency failed for", "subject": subject, "about": about}


func _say(entry: Dictionary, gap: float) -> void:
	if entry.has("tag"): _tag(entry.tag, entry.color, entry.verb, entry.subject, entry.about, gap)
	else: _kernel(entry.text, gap, entry.color)


func _body_errors() -> Array[Dictionary]:
	return [_error("heart0: no pulse"), _error("heart0: no pulse, resetting", &"warn"), _error("heart0: reset failed"),
		_failed("heart.service", "Heart"), _depend("blood-pressure.service", "Blood Pressure"), _depend("lungs.service", "Lungs"),
		_error("lung0: link down"), _error("lung1: link down"), _depend("brain.service", "Brain"), _depend("balance.service", "Balance"),
		_depend("eyes.target", "Eyes"), _error("eye0: signal lost"), _error("eye1: signal lost"), _depend("hands.target", "Hands"),
		_error("spine: bus error, 31 devices not responding")]


## The same errors for the failure screen: every death starts with them, the last one too.
func failure() -> Array[Dictionary]:
	var errors := _body_errors()
	for kind in _shuffled(SHORT_WAVES): errors.append_array(_wave(kind))
	return errors


## One error alone, the next ones closer and closer, then as many as the screen takes.
func _collapse(first: Array[Dictionary], count: int) -> void:
	var gap := FIRST_GAP
	for entry in first:
		_say(entry, gap * _rng.randf_range(.9, 1.1))
		gap = maxf(FASTEST_GAP, gap * GAP_SHRINK)
	var order: Array[int] = []
	var tagged := _shuffled(TAGGED_WAVES)
	while count > 0:
		if order.is_empty():
			# Each tagged wave comes once, between two plain ones.
			for plain in _shuffled(PLAIN_WAVES):
				order.append(plain)
				if not tagged.is_empty(): order.append(tagged.pop_back())
		for entry in _wave(order.pop_front()):
			if count == 0: break
			_say(entry, FLOOD_STEP)
			count -= 1
	_kernel("unit%d: lost" % unit, .5, &"bad")


func _shuffled(from: Array[int]) -> Array[int]:
	var rest := from.duplicate()
	var mixed: Array[int] = []
	while not rest.is_empty(): mixed.append(rest.pop_at(_rng.randi() % rest.size()))
	return mixed


func _hex(digits: int) -> String:
	var text := ""
	for i in digits: text += "%x" % (_rng.randi() % 16)
	return text


## A run of errors of one kind, so the flood has a texture.
func _wave(kind: int) -> Array[Dictionary]:
	var wave: Array[Dictionary] = []
	match kind:
		0:
			var sector := _rng.randi_range(20000, 90000)
			for i in _rng.randi_range(7, 13): wave.append(_error("mem0: I/O error, dev mem0, sector %d op 0x0:(READ) flags 0x80700" % (sector + i * 8)))
		1:
			var nerve := _rng.randi_range(10, 24)
			for i in _rng.randi_range(6, 10): wave.append(_error("nerve %d-1: device descriptor read/64, error -110" % (nerve + i)))
		2:
			for i in _rng.randi_range(5, 8): wave.append(_error("EXT4-fs error (device mem0): ext4_find_entry:1455: inode #%d: comm unit%d: reading directory lblock 0" % [_rng.randi_range(100, 99999), unit]))
		3:
			for limb: String in ["Left Arm", "Right Arm", "Left Leg", "Right Leg", "Neck", "Jaw", "Speech"]:
				wave.append(_depend(limb.to_lower().replace(" ", "-") + ".service", limb))
		4:
			for organ: String in ["Kidneys", "Liver", "Stomach", "Spleen", "Hearing", "Skin", "Body Heat", "Reflexes"]:
				wave.append(_failed(organ.to_lower().replace(" ", "-") + ".service", organ))
		5:
			for want: Array in [["sleep.timer", "Sleep"], ["hunger.timer", "Hunger"], ["pain.socket", "Pain"], ["voice.socket", "Voice"],
				["memory.mount", "/memory"], ["memory-recent.mount", "/memory/recent"], ["memory-names.mount", "/memory/names"]]:
				wave.append(_depend(want[0], want[1]))
		6:
			wave.append(_error("watchdog: BUG: soft lockup - CPU#0 stuck for 22s! [unit%d:%d]" % [unit, unit]))
			for text: String in ["CPU: 0 PID: %d Comm: unit%d Tainted: G      D W   4.19.0-dispatch #1" % [unit, unit], "RIP: 0010:breathe+0x2f/0x90 [lungs]",
				"RAX: %s RBX: %s RCX: %s" % [_hex(16), _hex(16), _hex(16)], "RDX: %s RSI: %s RDI: %s" % [_hex(16), _hex(16), _hex(16)], "Call Trace:",
				" pump_blood+0x1c4/0x310 [heart]", " stay_upright+0x88/0x140 [balance]", " do_syscall_64+0x55/0x110"]:
				wave.append(_error(text, &"fg"))
		7:
			for i in _rng.randi_range(4, 7): wave.append(_error("unit%d[%d]: segfault at %s ip %s sp %s error 4 in cortex.so" % [unit, unit, _hex(12), _hex(12), _hex(12)], &"warn"))
		8:
			for i in _rng.randi_range(6, 10): wave.append(_error("Buffer I/O error on dev mem0, logical block %d, lost async page write" % _rng.randi_range(1000, 99999)))
	return wave


## The console is cleared first, so nothing red competes with the verdict.
func _request(next: int, restarts: int, denied: bool) -> void:
	_wipe = true
	_kernel("dispatch[1]: unit%d.service: Main process exited, code=killed, status=9/KILL" % unit, CALM_STEP)
	if denied:
		_kernel("dispatch[1]: unit%d.service: Strike order open, not restarting." % unit, CALM_STEP)
		return
	_kernel("dispatch[1]: unit%d.service: Scheduled restart job, restart counter is at %d." % [next, restarts], CALM_STEP)
	_put([["         Starting ", &"fg"], ["reprint@%d.service" % next, &"hi"], [" - Reprint Unit %d..." % next, &"fg"]], CALM_STEP)


func _approve(next: int, hold: float) -> void:
	_kernel("dispatch[1]: reprint@%d.service: 1 request, 1 approval" % next, .3)
	_blank()
	_banner(APPROVED, &"hi", hold)


## The refusal stands alone for a moment. Then the stop order reaches nobody.
func _deny(next: int, hold: float) -> void:
	_kernel("dispatch[1]: reprint@%d.service: 1 request, 0 approvals" % next, .3)
	_blank()
	_banner(DENIED, &"bad", hold)
	_kernel("dispatch[1]: fab0: sending stop order", .5)
	_kernel("dispatch[1]: fab0: control link down, no answer", .4)
	_tag("FAILED", &"bad", "Failed to stop", "fab0.service", "Body Fabricator", .4)


func _find_fabricator(next: int) -> void:
	_tag("  OK  ", &"ok", "Found device", "dev-fab0.device", "Body Fabricator", CALM_STEP)
	_kernel("fab0: template /units/%d loaded" % next, CALM_STEP)
	_kernel("fab0: metal ok, electronics ok, unknown material ok", CALM_STEP)


## What follows carries the next day's time stamps.
func _wait_a_day() -> void:
	for waited in WAITS:
		_put([["[", &"fg"], ["***   ", &"bad"], ["] A start job is running for ", &"fg"], ["Body Fabricator", &"hi"], [" (%s / no limit)" % waited, &"fg"]], WAIT_STEP)
	_uptime += WorldClock.DAY_SECONDS
