extends SceneTree
## The file that remembers how each unit was lost.

const FILE := "user://test_unit_history.json"
var failures: Array[String] = []


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)


func _run() -> void:
	if FileAccess.file_exists(FILE): DirAccess.remove_absolute(FILE)
	check(UnitHistory.path.is_empty(), "Nothing is written until the title opens the file")
	UnitHistory.lose("raker", 3)
	check(UnitHistory.entries.size() == 1 and not FileAccess.file_exists(FILE), "A loss without a file is remembered for the session only")

	UnitHistory.open(FILE)
	var first := UnitHistory.FIRST_UNIT
	check(DispatchNetwork.unit == first and UnitHistory.entries.is_empty(), "Without a file the first unit goes out")
	check(not UnitHistory.ending(first - 1).cause.is_empty() and UnitHistory.ending(first - 1) == UnitHistory.ending(first - 1), "The units before it have a fixed past")
	UnitHistory.lose("fall", 2)
	UnitHistory.lose("strike", 9)
	UnitHistory.open(FILE)
	check(DispatchNetwork.unit == first + 2, "The number carries on after a restart")
	check(UnitHistory.ending(first) == {"unit": first, "cause": "fall", "day": 2} and UnitHistory.ending(first + 1).cause == "strike", "Causes and days come back: %s" % [UnitHistory.entries])
	check(not FileAccess.file_exists(FILE + ".tmp"), "No half-written file is left")

	for i in UnitHistory.KEPT: UnitHistory.lose("hunger", 1)
	UnitHistory.open(FILE)
	check(UnitHistory.entries.size() == UnitHistory.KEPT and DispatchNetwork.unit == first + 2 + UnitHistory.KEPT, "The file stays small and keeps counting")

	for text: String in ["", "{", "[]", "{\"version\": 99, \"units\": []}", "{\"version\": %d, \"units\": [{\"unit\": \"x\"}]}" % UnitHistory.VERSION]:
		var file := FileAccess.open(FILE, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		UnitHistory.open(FILE)
		check(DispatchNetwork.unit == first and UnitHistory.entries.is_empty(), "A damaged file starts over: '%s'" % text)
	DirAccess.remove_absolute(FILE)
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: unit history file")
	quit(0 if failures.is_empty() else 1)
