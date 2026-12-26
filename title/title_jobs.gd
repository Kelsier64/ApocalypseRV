class_name TitleJobs
extends RefCounted
## The list of jobs under the menu. It keeps changing while the machine runs and stands still with it.

const POOL: Dictionary[int, String] = {12: "routes", 31: "sirens", 44: "curfew", 58: "searchlight", 63: "rations", 71: "water", 77: "census",
	85: "batteries", 102: "shelters", 118: "clinics", 126: "post", 140: "minefields"}
const REFRESH := .26
const SWAP := Vector2(4.0, 8.0) ## Seconds until another job takes a place in the list.

var _loads: Dictionary[int, float] = {}
var _until_refresh := 0.0
var _until_swap := 0.0


func clear() -> void:
	_loads.clear()
	_until_refresh = 0.0


func run(delta: float, count: int) -> void:
	_until_swap -= delta
	_until_refresh -= delta
	if _until_refresh > 0.0: return
	_until_refresh = REFRESH
	if _until_swap <= 0.0 and not _loads.is_empty():
		_until_swap = randf_range(SWAP.x, SWAP.y)
		_loads.erase(_loads.keys().pick_random())
	while _loads.size() < count: _loads[POOL.keys().filter(func(id: int) -> bool: return not _loads.has(id)).pick_random()] = _load()
	_loads.sort()
	for id in _loads:
		if randf() < .4: _loads[id] = _load()


static func _load() -> float:
	return pow(randf(), 3.0) * 9.0


## "copying" is the unit being printed, or nothing.
func rows(copying := 0, printed := 0) -> PackedStringArray:
	if _loads.is_empty(): return []
	var lines: PackedStringArray = ["PID JOB              CPU", _row(1, "dispatch", "0.1")]
	for id in _loads: lines.append(_row(id, POOL[id], "%.1f" % _loads[id]))
	if copying > 0: lines.append(_row(copying, "cp", "97.%d" % (printed % 10)))
	lines.append(_row(200, "command", "lost"))
	return lines


static func _row(id: int, name: String, state: String) -> String:
	return "%3d %-14s%6s" % [id, name, state]
