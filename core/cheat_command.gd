class_name CheatCommand
extends RefCounted
## Parse the whole line before either shell touches its own state.

const RESOURCES := ["fuel", "power", "materials"]
const COMMON := RESOURCES + ["god"]
const TITLE := COMMON + ["skip"]
const RV := COMMON + ["fly"]
const WORLD := ["time", "weather", "wind"]

var error := ""
var toggles := PackedStringArray()
var mode := "flip"
var all_off := false
var setting := ""
var values := PackedStringArray()


func _init(args: PackedStringArray, available: Array) -> void:
	if args.is_empty(): return
	for word in args:
		if (word in ["skip", "seed"] and available == RV) or ((word == "fly" or word in WORLD) and available == TITLE):
			error = word + ": not available here"
			return
	if args[0] == "seed" or args[0] in WORLD:
		setting = args[0]
		values = args.slice(1)
		if values.is_empty(): error = setting + ": missing value"
		return
	toggles = args.duplicate()
	if toggles[-1] in ["on", "off"]:
		mode = toggles[-1]
		toggles.remove_at(toggles.size() - 1)
		if toggles.is_empty() and mode == "off":
			all_off = true
			toggles = PackedStringArray(available)
	if toggles.is_empty(): error = "toggle required"
	for name in toggles:
		if name not in available or toggles.count(name) != 1:
			error = "invalid toggle: " + name
			return


func enabled(current: bool) -> bool:
	return not current if mode == "flip" else mode == "on"
