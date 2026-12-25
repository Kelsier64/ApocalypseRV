class_name UnitHistory
## How the units before the current one ended. Kept in a file of its own, because the F6 checkpoint is
## frozen and a lost run must outlive every save. Only losses are recorded: quitting keeps the unit.

const PATH := "user://unit_history.json"
const VERSION := 1
const FIRST_UNIT := 47
const KEPT := 100 ## Entries on file; older ones read as the units before the player's first.
const BEFORE: Array[Array] = [["raker", 6], ["fall", 2], ["strike", 4], ["hunger", 9], ["raker", 1], ["rv", 3]]

static var path := "" ## Empty until the title opens the file, so playgrounds and tests never write it.
static var entries: Array[Dictionary] = []


## Reads the file and passes the number of the next unit on. A damaged file counts as empty.
static func open(from := PATH) -> void:
	path = from
	entries = []
	var json := JSON.new()
	var data: Variant = json.data if FileAccess.file_exists(path) and json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if data is Dictionary and data.get("version") == VERSION and data.get("units") is Array:
		for entry: Variant in data.units:
			if not _valid(entry): break
			entries.append({"unit": int(entry.unit), "cause": entry.cause, "day": int(entry.day)})
	DispatchNetwork.unit = FIRST_UNIT if entries.is_empty() else entries[-1].unit + 1


static func _valid(entry: Variant) -> bool:
	return entry is Dictionary and entry.get("unit") is float and entry.get("cause") is String and entry.get("day") is float


## Files the current unit as lost and hands its place to the next one.
static func lose(cause: String, day: int) -> void:
	entries.append({"unit": DispatchNetwork.unit, "cause": cause, "day": day})
	if entries.size() > KEPT: entries = entries.slice(-KEPT)
	DispatchNetwork.unit += 1
	if path.is_empty(): return
	# A crash while writing leaves the earlier file whole.
	var pending := path + ".tmp"
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if file == null:
		push_warning("Unit history not saved: " + error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({"version": VERSION, "units": entries}, "\t"))
	file.close()
	var error := DirAccess.rename_absolute(pending, path)
	if error != OK: push_warning("Unit history not saved: " + error_string(error))


## The cause and day of one earlier unit. Those before the player's first one are the network's own past.
static func ending(unit: int) -> Dictionary:
	for i in range(entries.size() - 1, -1, -1):
		if entries[i].unit == unit: return entries[i]
	var past: Array = BEFORE[posmod(FIRST_UNIT - 1 - unit, BEFORE.size())]
	return {"unit": unit, "cause": past[0], "day": past[1]}
