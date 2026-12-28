extends RefCounted
class_name RelayHaze
## The air around a relay station with a walk: its own pale mist, or blowing sand
## on dry ground, so nobody sees far from the road end to the door. It belongs to
## the place and is tuned apart from the weather, which it neither reads nor writes.

## A camera this far from the last lookup asks the planner again.
const LOOKUP := 16.0
## Samples along the walk and to either side of it that decide what grows there.
const STEPS := 5
const SIDE := 24.0

## What a station's surroundings settle once, so its air never changes underway.
class Air:
	var trees := 0.0 ## Mean chance of a trunk around the walk.
	var sand := false ## Blowing sand instead of mist.
	var reach := 1.0 ## Scales the distance at which everything is hidden.
	var phase := 0.0 ## Offsets the sand walls between stations.

## Metres outside a station's ground: its lot and the walk from the road end.
static func outside(site: SitePlan, point: Vector2) -> float:
	return maxf(minf(site.walk_distance(point), site.distance_to(point)), 0.0)

## How far out a station's air starts to gather; longer walks reach farther.
static func lead(site: SitePlan, profile: WorldAtmosphereProfile) -> float:
	return lerpf(profile.relay_lead.x, profile.relay_lead.y, clampf(inverse_lerp(SitePlanner.MIN_WALK, SitePlanner.MAX_WALK, site.walk), 0.0, 1.0))

## 0 away from every such station, 1 on its ground, at the last sampled point.
var amount := 0.0
## 0 on open ground, 1 where trees already break up the view.
var forest := 0.0
## Air of the nearest station; null away from all of them.
var air: Air
## Nearest station in reach, also before its air begins; null when there is none.
var site: SitePlan
## Metres outside that station's ground.
var away := INF
var _field: WorldField
var _from := Vector2.INF
var _sites: Array[SitePlan] = []
var _airs: Dictionary[String, Air] = {}

func clear() -> void:
	amount = 0.0
	forest = 0.0
	air = null
	site = null
	away = INF

func sample(field: WorldField, point: Vector2, profile: WorldAtmosphereProfile) -> void:
	clear()
	var reach := maxf(profile.relay_lead.x, profile.relay_lead.y)
	if field != _field:
		_field = field
		_from = Vector2.INF
		_airs.clear()
	if _from.distance_to(point) > LOOKUP or not _from.is_finite():
		_from = point
		_sites.clear()
		for station in field.locations.relays(point, reach + SitePlanner.MAX_WALK + LOOKUP):
			var plan: SitePlan = station.plan
			if plan.walk > 0.0 and outside(plan, point) < reach + LOOKUP: _sites.append(plan)
	for plan in _sites:
		var distance := outside(plan, point)
		if distance < away:
			away = distance
			site = plan
		var near := 1.0 - smoothstep(profile.relay_margin, lead(plan, profile), distance)
		if near <= amount: continue
		amount = near
		if not _airs.has(plan.id): _airs[plan.id] = air_of(field, plan, profile)
		air = _airs[plan.id]
		forest = smoothstep(profile.relay_forest_trees.x, profile.relay_forest_trees.y, air.trees)

static func air_of(field: WorldField, site: SitePlan, profile: WorldAtmosphereProfile) -> Air:
	var result := Air.new()
	var side := site.door_court.direction_to(site.connection).orthogonal() * SIDE
	var dryness := 0.0
	for i in STEPS:
		var middle := site.door_court.lerp(site.connection, float(i) / (STEPS - 1))
		for at: Vector2 in [middle - side, middle, middle + side]:
			result.trees += field.tree_chance(at) / (STEPS * 3)
			dryness += WorldWind.dryness_for(field.biome_at(at)) / (STEPS * 3)
	result.sand = dryness >= profile.relay_sand_dryness
	var random := RandomNumberGenerator.new()
	random.seed = hash([field.world_seed, site.id, "relay_air"])
	result.reach = 1.0 + random.randf_range(-1.0, 1.0) * profile.relay_reach_spread
	result.phase = random.randf()
	return result

## 0 to 1: a wall of sand passing at this real second. One comes in every
## relay_wall_every seconds, at its own moment, so the player cannot count it out.
static func wall(seconds: float, phase: float, profile: WorldAtmosphereProfile) -> float:
	var shape := profile.relay_wall_time
	var every := maxf(profile.relay_wall_every, shape.x + shape.y + shape.z)
	var turn := seconds / every + phase
	var spare := every - shape.x - shape.y - shape.z
	var into := fposmod(turn, 1.0) * every - spare * WorldWind.roll(floori(turn), roundi(phase * 65536.0), 0x57414c4c)
	return smoothstep(0.0, shape.x, into) * (1.0 - smoothstep(shape.x + shape.y, shape.x + shape.y + shape.z, into))
