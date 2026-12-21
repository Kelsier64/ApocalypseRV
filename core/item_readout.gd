extends RefCounted
## Convert inventory records without instantiating world items or saving UI state.
var charge := -1
var count := ""
var detail := ""

func _init(item: Dictionary, weapon: Dictionary = {}) -> void:
	var state: Dictionary = item.get("state", {})
	if state.has("battery"):
		_power(state.battery.charge, state.battery.capacity)
	elif state.has("training_terminal"):
		_power(state.training_terminal.internal_charge, 100.0)
	elif state.has("flashlight"):
		_power(state.flashlight.charge, Flashlight.FULL_CHARGE)
		detail += "   ON" if state.flashlight.on else "   OFF"
	elif state.has("pistol"):
		count = "%d/%d" % [state.pistol.loaded_rounds, PistolRules.MAGAZINE_CAPACITY]
		detail = "RND %s   RSV %d" % [count, weapon.get("reserve", 0)]
		if weapon.get("reload_remaining", 0.0) > 0:
			detail += "   RELOAD %.1fs" % weapon.reload_remaining
		if not weapon.get("can_use", true): detail += "   UNAVAILABLE"
	elif state.has("ammo"):
		count = str(state.ammo.rounds)
		detail = "RND " + count
	if item.get("is_large", false):
		detail = ("2H   " + detail).strip_edges()

func _power(value: float, capacity: float) -> void:
	charge = clampi(ceili(100.0 * value / maxf(capacity, .001)), 0, 100)
	detail = "BAT " + _meter(charge)

static func _meter(percent: int) -> String:
	var filled := roundi(percent / 10.0)
	return "%s%s %3d%%" % ["█".repeat(filled), "░".repeat(10 - filled), percent]

static func progress(data: Dictionary) -> String:
	if data.is_empty(): return ""
	var percent := clampi(int(100.0 * float(data.elapsed) / float(data.seconds)), 0, 100)
	return "%s %s" % [str(data.action).to_upper(), _meter(percent)]
