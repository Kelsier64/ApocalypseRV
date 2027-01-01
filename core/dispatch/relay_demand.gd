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
## The supply an online station asks for, and an abandoned one once it is repaired.
## The supervisor also lists it while it believes the station is online.
var item := ""
var count := 1

static func random_for(seed_value: int, id: String, domain: String) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = ("dispatch:%d:%s:%s:%d" % [seed_value, id, domain, VERSION]).hash()
	return random

## The state alone, for world generation, which knows no recipes.
static func rolled_state(seed_value: int, id: String, profile: DispatchProfile, second := false) -> State:
	if second: return State.ABANDONED
	return State.ONLINE if random_for(seed_value, id, "state").randf() < profile.online_share else State.ABANDONED

static func create(seed_value: int, id: String, distance: float, known_recipes: PackedStringArray,
		profile: DispatchProfile, second := false, opening := false) -> RelayDemand:
	var result := RelayDemand.new()
	result.station_id = id
	result.band = profile.band(distance)
	result.state = State.ONLINE if opening else rolled_state(seed_value, id, profile, second)
	if not second:
		var roll := random_for(seed_value, id, "state")
		roll.randf() # The state's own draw.
		result.stale = result.state == State.ABANDONED and roll.randf() < profile.stale_share
	var pool := Array(profile.demand_items(known_recipes, opening))
	if pool.is_empty(): result.state = State.ABANDONED
	# The battery already went into the socket; the station asks for something else after it.
	if result.needs_power(): pool = pool.filter(func(supply: String) -> bool: return supply not in profile.power_items)
	var pick := random_for(seed_value, id, "item")
	if pool.is_empty(): result.stale = false
	else:
		result.item = pool[pick.randi_range(0, pool.size() - 1)]
		result.count = 1 if opening else pick.randi_range(1, profile.band_counts[result.band])
	return result

## Abandoned stations first need one battery in their socket. DispatchQuota knows
## which ones have had theirs.
func needs_power() -> bool:
	return state == State.ABANDONED

## What the supervisor's list shows: a stale station keeps its listed supply
## until the player has revealed it, and a repaired one asks for it.
func listed(revealed: bool, repaired: bool) -> Dictionary:
	var power := needs_power() and not repaired and (revealed or not stale)
	return {"power": power, "item": "" if power else item, "count": 1 if power else count}
