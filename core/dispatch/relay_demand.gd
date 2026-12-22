extends RefCounted
class_name RelayDemand
## What one relay station needs. Derived only from the world seed, the station
## id, its distance from the opening and the recipes the player knows, so it can
## be rebuilt at any time instead of being saved.
enum State { ONLINE, ABANDONED }
const VERSION := 1
var station_id: String
var state := State.ONLINE
## Abandoned, but the supervisor lists it as online until the player arrives.
var stale := false
var band := 0
var reward := 0
## The supply the supervisor lists while it believes the station is online.
var item := ""
var count := 1
var _power: PackedStringArray

static func random_for(seed_value: int, id: String, domain: String) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = ("dispatch:%d:%s:%s:%d" % [seed_value, id, domain, VERSION]).hash()
	return random

## The state alone, for world generation, which knows no recipes.
static func rolled_state(seed_value: int, id: String, profile: DispatchProfile, tutorial := false) -> State:
	if tutorial: return State.ABANDONED
	return State.ONLINE if random_for(seed_value, id, "state").randf() < profile.online_share else State.ABANDONED

static func create(seed_value: int, id: String, distance: float, known_recipes: PackedStringArray,
		profile: DispatchProfile, tutorial := false) -> RelayDemand:
	var result := RelayDemand.new()
	result.station_id = id
	result._power = profile.power_items
	result.band = profile.band(distance)
	result.reward = profile.band_rewards[result.band]
	result.state = rolled_state(seed_value, id, profile, tutorial)
	if not tutorial:
		var roll := random_for(seed_value, id, "state")
		roll.randf() # The state's own draw.
		result.stale = result.state == State.ABANDONED and roll.randf() < profile.stale_share
	# Abandoned stations draw an item too: a stale one lists it until revealed.
	var pool := profile.demand_items(known_recipes)
	var pick := random_for(seed_value, id, "item")
	if pool.is_empty():
		result.stale = false
		result.state = State.ABANDONED
	else:
		result.item = pool[pick.randi_range(0, pool.size() - 1)]
		result.count = pick.randi_range(1, profile.band_counts[result.band])
	return result

## Abandoned stations always need one battery in their socket.
func needs_power() -> bool:
	return state == State.ABANDONED

func needed_count() -> int:
	return 1 if needs_power() else count

func accepts(item_name: String) -> bool:
	return item_name in _power if needs_power() else item_name == item

## What the supervisor's list shows: a stale station keeps its listed supply
## until the player has revealed it.
func listed(revealed: bool) -> Dictionary:
	var power := needs_power() and (revealed or not stale)
	return {"power": power, "item": "" if power else item, "count": 1 if power else count}
