extends RefCounted
class_name LighthouseGiantSpawns
## Rolls the lighthouse giant per encounter cell and night, separate from every
## other spawn RNG. It uses the Slender Speaker's cells, distances and body size.
## A cell can roll again on another night. The rolls are not saved: a reload draws
## the same ones, and a giant already walking blocks a second.
const SCENE := "res://enemies/lighthouse_giant/lighthouse_giant.tscn"
## Per 1500 m cell on a clear night.
const CHANCE := 0.25
const MAX_DAYLIGHT := 0.02
## A little dawn is allowed before a walking giant puts its lamp out.
const LEAVE_DAYLIGHT := 0.15
const TREE_CLEARANCE := 0.7

## Night without fog. The Slender Speaker starts at WorldWeather.FOG_LIGHT, so no
## weather suits both.
static func weather_allows(clock: WorldClock) -> bool:
	return clock != null and clock.daylight() <= MAX_DAYLIGHT and clock.weather.sample().z < WorldWeather.FOG_LIGHT

static func night_holds(clock: WorldClock) -> bool:
	return clock.daylight() <= LEAVE_DAYLIGHT and clock.weather.sample().z < WorldWeather.FOG_LIGHT

## The hours after midnight belong to the evening before.
static func night_of(clock: WorldClock) -> int:
	return clock.day_number() - (1 if clock.hour_of_day() < 12.0 else 0)

## Same shape as SlenderSpeakerSpawns.plan: one tile of the cell and its candidates.
static func plan(field: WorldField, segment: Vector2i, night: int) -> Dictionary:
	var rng := field.regions.rng(segment, "lighthouse_giant_night_%d" % night)
	if rng.randf() >= CHANCE: return {"segment": segment, "tile": null, "candidates": []}
	var length := SlenderSpeakerSpawns.SEGMENT_LENGTH
	var anchor := Vector3((segment.x + rng.randf()) * length, 0, -(segment.y + rng.randf()) * length)
	var tile := field.tiles.at(anchor, field.profile)
	var bounds := field.tiles.rect(tile, field.profile).grow(-8.0)
	var candidates: Array[Vector3] = []
	for attempt in range(24):
		var p := bounds.position + Vector2(rng.randf(), rng.randf()) * bounds.size
		var point := Vector3(p.x, field.height_at(p.x, p.y), p.y)
		if static_valid(field, point): candidates.append(point)
	return {"segment": segment, "tile": tile, "candidates": candidates}

## Any landscape: dry, walkable ground away from roads and sites.
static func static_valid(field: WorldField, point: Vector3) -> bool:
	if not point.is_finite() or Vector2(point.x, point.z).distance_to(RelayDirectory.opening_point(field)) < SlenderSpeakerSpawns.SAFE_RADIUS: return false
	return SlenderSpeakerSpawns.ground_valid(field, point, field.surface(point.x, point.z))

static func clear_of_trees(field: WorldField, point: Vector3) -> bool:
	var tile := field.tiles.at(point, field.profile)
	for key in field.tiles.span(tile, tile, 1):
		var trees := field.trees(key)
		for index in trees.size():
			if field.destroyed_trees.has(TreeImpact.forest_id(key, index)): continue
			if (trees[index].point - point).slide(Vector3.UP).length() < SlenderSpeakerSpawns.RADIUS + TREE_CLEARANCE: return false
	return true
