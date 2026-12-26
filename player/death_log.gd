class_name DeathLog
extends RefCounted
## One death as the dispatch computer's console prints it: a first error, a flood of them, a cleared
## screen, then the approval in banner letters. Colors follow journalctl on the Linux console palette.

const COLORS: Dictionary[StringName, Color] = {&"fg": Color("aaaaaa"), &"hi": Color.WHITE, &"ok": Color("55ff55"), &"warn": Color("ffff55"), &"bad": Color("ff5555")}
const APPROVED: Array[String] = ["REPRINT", "APPROVED"]
const PANIC: Array[String] = ["FATAL COPY", "ERROR"]
const FIRST_GAP := .36 ## Seconds from the first error to the second; each later gap is shorter.
const GAP_SHRINK := .79
const FASTEST_GAP := .011
const FLOOD_STEP := .0085
const CALM_STEP := .07
const BANNER_STEP := .018
const FLOOD_LINES := 80
const TAGGED_WAVES: Array[int] = [3, 4, 5]
const PLAIN_WAVES: Array[int] = [0, 1, 2, 6, 7, 8]
const LETTERS: Dictionary[String, String] = {
	"A": ".###.|#...#|#...#|#####|#...#|#...#|#...#", "C": ".###.|#...#|#....|#....|#....|#...#|.###.",
	"D": "####.|#...#|#...#|#...#|#...#|#...#|####.", "E": "#####|#....|#....|####.|#....|#....|#####",
	"F": "#####|#....|#....|####.|#....|#....|#....", "I": "#####|..#..|..#..|..#..|..#..|..#..|#####",
	"L": "#....|#....|#....|#....|#....|#....|#####", "N": "#...#|##..#|##..#|#.#.#|#..##|#..##|#...#",
	"O": ".###.|#...#|#...#|#...#|#...#|#...#|.###.", "P": "####.|#...#|#...#|####.|#....|#....|#....",
	"R": "####.|#...#|#...#|####.|#.#..|#..#.|#...#", "T": "#####|..#..|..#..|..#..|..#..|..#..|..#..",
	"V": "#...#|#...#|#...#|#...#|#...#|.#.#.|..#..", "Y": "#...#|#...#|.#.#.|..#..|..#..|..#..|..#..",
	" ": "..|..|..|..|..|..|.."}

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
static func reprint(lost: int, next: int, restarts: int, seconds: float, remark := "", remark_hold := 0.0) -> DeathLog:
	var log_ := DeathLog.new(lost)
	log_._collapse(log_._body_errors(), FLOOD_LINES)
	log_._request(next, restarts)
	log_._tag("  OK  ", &"ok", "Found device", "dev-fab0.device", "Body Fabricator", CALM_STEP)
	log_._kernel("fab0: template /units/%d loaded" % next, CALM_STEP)
	log_._kernel("fab0: metal ok, electronics ok, unknown material ok", CALM_STEP)
	if not remark.is_empty(): log_._kernel("dispatch[1]: " + remark, remark_hold, &"hi")
	log_._approve(next, 1.2)
	log_._tag("  OK  ", &"ok", "Started", "reprint@%d.service" % next, "Reprint Unit %d" % next)
	log_.length = seconds + remark_hold
	return log_


## The same approval with nothing left to print it on, down to the crash that carries the title.
static func lost(gone: int, next: int) -> DeathLog:
	var log_ := DeathLog.new(gone)
	var errors: Array[Dictionary] = [_error("vehicle1: hull breach, all sections"), _error("vehicle-power: battery not responding"),
		_error("fab0: USB disconnect, device number 2"), _error("vehicle1: no carrier")]
	errors.append_array(log_._body_errors())
	log_._collapse(errors, FLOOD_LINES * 3 / 2)
	log_._request(next, 0)
	log_._approve(next, 1.0)
	log_._tag(" TIME ", &"bad", "Timed out waiting for device", "dev-fab0.device", "Body Fabricator", .2)
	log_._kernel("fab0: no such device, continuing", .5, &"warn")
	for text in log_._oops(next): log_._kernel(text, .016)
	log_._kernel("Kernel panic - not syncing: fatal copy error", .25, &"bad")
	log_._blank()
	log_._banner(PANIC, &"bad", 2.6)
	log_._kernel("Rebooting in 3 seconds..", 3.0)
	log_.length = log_._at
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


## The console is cleared first, so nothing red competes with the approval.
func _request(next: int, restarts: int) -> void:
	_wipe = true
	_kernel("dispatch[1]: unit%d.service: Main process exited, code=killed, status=9/KILL" % unit, CALM_STEP)
	_kernel("dispatch[1]: unit%d.service: Scheduled restart job, restart counter is at %d." % [next, restarts], CALM_STEP)
	_put([["         Starting ", &"fg"], ["reprint@%d.service" % next, &"hi"], [" - Reprint Unit %d..." % next, &"fg"]], CALM_STEP)


func _approve(next: int, hold: float) -> void:
	_kernel("dispatch[1]: reprint@%d.service: 1 request, 1 approval" % next, .3)
	_blank()
	_banner(APPROVED, &"hi", hold)


func _oops(next: int) -> Array[String]:
	var code := PackedStringArray()
	for i in 22: code.append(_hex(2))
	var none := "0".repeat(16)
	return ["BUG: unable to handle kernel NULL pointer dereference at " + none, "Oops: 0002 [#1] PREEMPT SMP",
		"CPU: 0 PID: %d Comm: cp Not tainted 4.19.0-dispatch #1" % next, "Hardware name: Dispatch Vehicle Unit/VCU-2, BIOS 1.04",
		"RIP: 0010:copy_unit+0x2f/0x90 [fabricator]", "Code: " + " ".join(code), "RSP: 0018:ffff%s EFLAGS: 00010246" % _hex(12),
		"RAX: %s RBX: ffff%s RCX: %s30" % [none, _hex(12), "0".repeat(14)], "RDX: %s2f RSI: ffff%s RDI: %s" % ["0".repeat(14), _hex(12), none],
		"RBP: ffff%s R08: ffff%s R09: %s" % [_hex(12), _hex(12), none], "Call Trace:", " fabricator_print+0x1c4/0x310 [fabricator]",
		" dispatch_reprint+0x88/0x140 [dispatch]", " vfs_write+0xb1/0x1a0", " ksys_write+0x5a/0xd0", " do_syscall_64+0x55/0x110",
		" entry_SYSCALL_64_after_hwframe+0x44/0xa9", "---[ end trace %s ]---" % _hex(16)]
