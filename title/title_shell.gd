class_name TitleShell
extends RefCounted
## What the terminal answers, and what the menu's items do: they type these commands. The others hint at the network's state and never explain it.

const HELD := ["orders", "log", "original"]
const LOG_SHOWN := 6
var _screen: TitleScreen
var pending := {}
var pending_seed := -1


func _init(screen: TitleScreen) -> void:
	_screen = screen


func run(command: String) -> void:
	var words := command.strip_edges().split(" ", false)
	var beat := _screen.command_beat()
	if await _answer(beat, words[0], words.slice(1)) and await beat.wait(.06): _screen.prompt()


## False when the command left the prompt to something else.
func _answer(beat: TitleBeat, command: String, words: PackedStringArray) -> bool:
	var unit := _screen.unit
	var current := "unit%d" % unit
	var target := ""
	for word in words:
		if not word.begins_with("-"): target = word.trim_prefix("./")
	var number := target.trim_prefix("unit")
	var earlier := target.begins_with("unit") and number.is_valid_int() and number.to_int() < unit
	match command:
		"cheat": _cheat(words)
		"help":
			if words == PackedStringArray(["cheat"]):
				_screen.say("cheat: command not found")
				return true
			_screen.say("ls  cat  rm  cp  ps  kill  who  whoami  mail  ping")
			_screen.say("clear  settings  dispatch  reboot  exit")
		"ls":
			_screen.put(["log  orders  ", ["original", &"bad"], "  ", ["unit%d" % (unit - 1), &"dim"], "  ", [current, &"user"]])
		"cat": _read(target, current, earlier)
		"rm":
			if target == current:
				if not await _erase(beat): return false
			elif earlier: _screen.say("rm: %s: already lost" % target)
			elif target in HELD: _screen.say("rm: cannot remove '%s': Operation not permitted" % target)
			elif target.is_empty(): _screen.say("rm: nothing to remove")
			else: _screen.say("rm: cannot remove '%s': No such file or directory" % target)
		"cp": _screen.say("cp: %s already exists" % current)
		"ps":
			_screen.say("  1  dispatch  running")
			_screen.say(" %d  unit%d    <defunct>" % [unit - 1, unit - 1])
			_screen.say(" %d  %s    waiting" % [unit, current])
		"kill":
			var id := target.to_int() if target.is_valid_int() else 0
			if target == current or id == unit: _screen.say("kill: %s: not alive yet" % current)
			elif earlier or id > 1 and id < unit: _screen.say("kill: already dead")
			else: _screen.say("kill: who?" if target.is_empty() else "kill: Operation not permitted")
		"who": _screen.say(current + "   tty1")
		"whoami": _screen.say(current)
		"mail": _screen.say("No mail.")
		"ping":
			if not target.is_empty(): _screen.say("PING " + target)
			for i in 3:
				if not await beat.wait(.7): return false
				_screen.say("No reply.")
			_screen.say("3 sent, 0 received")
		"sudo":
			_screen.say(current + " is not in the sudoers file.")
			_screen.say("This incident will be reported.")
			if not await beat.wait(1.2): return false
			_screen.say("Report: no reply.")
		"clear": _screen.feed.clear()
		"settings": _screen.settings.open()
		"dispatch", "./dispatch":
			if _dispatch(words, target, earlier): return false
		"reboot":
			_screen.play(TitleScreen.Mode.MENU)
			return false
		"exit", "logout", "quit":
			_screen.say("logout")
			_screen.quit()
			return false
		_: _screen.say(command.left(36) + ": command not found")
	return true


func _cheat(words: PackedStringArray) -> void:
	var command := CheatCommand.new(words, CheatCommand.TITLE)
	if not command.error.is_empty():
		_screen.say("cheat: " + command.error)
		return
	if command.setting == "seed":
		var value := command.values[0]
		if command.values.size() != 1 or (value != "off" and not _valid_seed(value)):
			_screen.say("seed: expected number or off")
			return
		pending_seed = -1 if value == "off" else value.to_int()
	for toggle in command.toggles:
		pending[toggle] = command.enabled(pending.get(toggle, false))
	for toggle: String in CheatCommand.TITLE:
		_screen.say("%s: %s" % [toggle, "on" if pending.get(toggle, false) else "off"])
	_screen.say("seed: " + ("off" if pending_seed < 0 else str(pending_seed)))


func _valid_seed(value: String) -> bool:
	if not value.is_valid_int() or value.left(1) in ["-", "+"]: return false
	var digits := value.lstrip("0")
	return digits.length() < 19 or (digits.length() == 19 and digits <= "9223372036854775807")


## True once the unit is on its way. The next unit after a lost one goes out on the same difficulty unless told otherwise.
func _dispatch(words: PackedStringArray, target: String, earlier: bool) -> bool:
	var unit := _screen.unit
	var levels := Difficulty.names()
	var level := -1
	for word in words:
		if not word.begins_with("-"): continue
		level = levels.find(word.trim_prefix("--"))
		if level < 0:
			_screen.say("dispatch: unknown option '%s'" % word)
			return false
	if earlier: _screen.say("dispatch: %s: already lost" % target)
	elif target not in ["", "unit%d" % unit, str(unit)]: _screen.say("dispatch: %s: no such unit" % target)
	elif level < 0 and _screen.mode == TitleScreen.Mode.MENU:
		_screen.say("dispatch: difficulty not set (--%s)" % ", --".join(levels))
		_screen.choose_difficulty()
	else:
		if level >= 0: Difficulty.current = level as Difficulty.Level
		_screen.start()
		return true
	return false


func _read(target: String, current: String, earlier: bool) -> void:
	if target.is_empty(): _screen.say("cat: nothing to read")
	elif target == "log":
		for unit in range(_screen.unit - LOG_SHOWN, _screen.unit):
			var ending := UnitHistory.ending(unit)
			_screen.say("unit%d: %s, day %d" % [unit, ending.cause, ending.day])
	elif target == "orders":
		_screen.say("Keep the supply line open.")
		_screen.say("Wait for new orders.")
	elif target == current: _screen.say("cat: %s: Is a body" % current)
	elif earlier: _screen.say("cat: %s: nothing left to read" % target)
	else: _screen.say("cat: %s: No such file or directory" % target)


## From the head down, and then another one is copied.
func _erase(beat: TitleBeat) -> bool:
	while not _screen.paper.is_empty():
		_screen.paper.pop_back()
		_screen.printed = _screen.paper.size()
		if not await beat.wait(.016): return false
	_screen.events.watching = false
	if not await beat.wait(.9): return false
	_screen.warn("cp: unit%d is missing, copying again" % _screen.unit)
	return await beat.wait(.5) and await _screen.print_body(beat)
