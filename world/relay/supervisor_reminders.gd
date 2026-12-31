extends RefCounted
class_name SupervisorReminders
## What the supervisor says about the world around the RV: fog and darkness as they set in, and now and then a giant it takes for a working unit.

const FOG := "advisory . fog ahead . remain on route . end of message ."
const NIGHT := "all units . do not leave the road in the dark . end of message ."
## Amounts of fog and darkness at which a reminder comes, and below which it may come again.
const FOG_SETS := Vector2(WorldWeather.FOG_LIGHT * 0.9, WorldWeather.FOG_LIGHT * 0.5)
const DARK_SETS := Vector2(0.8, 0.6)

var _on: Dictionary[StringName, bool] = {}
var _met: Dictionary[int, bool] = {} ## Giants that have had their one roll.


func update(network: DispatchNetwork) -> void:
	var clock := network.get_parent().get_node_or_null("WorldClock") as WorldClock
	if clock != null:
		if _sets_in(&"fog", clock.effective_visual_weather().z, FOG_SETS): _say(network, FOG)
		if _sets_in(&"night", 1.0 - clock.daylight(), DARK_SETS): _say(network, NIGHT)
	var point: Variant = network.rv_point()
	if point == null or network.dispatch == null: return
	for giant in network.giants(point, DispatchNetwork.rules().giant_range):
		if _met.has(giant.get_instance_id()): continue
		_met[giant.get_instance_id()] = true
		if SignalSchedule.random_for(giant.get("serial"), "giant", "misread").randf() < DispatchNetwork.rules().giant_chance:
			_say(network, misread(giant))


## True once when a condition begins. What already holds at the first look is not news.
func _sets_in(what: StringName, amount: float, limits: Vector2) -> bool:
	var known := _on.has(what)
	var was: bool = _on.get(what, false)
	_on[what] = amount >= limits.x or was and amount >= limits.y
	return known and _on[what] and not was


func _say(network: DispatchNetwork, line: String) -> void:
	network.reminded.emit(PackedStringArray([line]))


## A real giant, reported as a unit in working order.
static func misread(giant: Node3D) -> String:
	return "warning unit %s . ahead . status nominal ." % SupervisorVoice.giant_unit(giant)
