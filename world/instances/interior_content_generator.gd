extends RefCounted
class_name InteriorContentGenerator
## Rolls supplies and encounters from independent streams over one seeded layout.

const Placement := preload("res://world/instances/interior_content_placement.gd")
enum Species { APPARITION, RAKER }

var _inside: Node3D
var _rules: InteriorContentRules
var _prefix: String
var _loot: RandomNumberGenerator
var _positions: RandomNumberGenerator
var _placement: Placement


func _init(inside: Node3D) -> void:
	_inside = inside
	_rules = inside.profile.content_rules
	var scope: String = inside.instance_id if not inside.instance_id.is_empty() else "seed:%d" % inside.layout.seed
	_prefix = "%s:%s:" % [inside.profile_id, scope]
	_loot = _stream(0x4c4f4f54)
	_positions = _stream(0x4b554e4b)
	_placement = Placement.new(inside, _positions)


func populate(content: Dictionary, facility_sources: Array[BunkerFacilityProp]) -> bool:
	for generator: BunkerGenerator in _inside.generators:
		var data := PoiFurniturePlacementRules.data_for(generator)
		_placement.occupied.append_array(PoiFurniturePlacementRules.reserved_clearance(data, generator.global_transform))
	for source in facility_sources:
		if source.kind == BunkerFacilityProp.Kind.PIPE:
			_placement.occupied.append(source.drop_clearance(source.global_transform))
	var eligible := eligible_rooms(_inside.layout, _inside.profile)
	var distances := InteriorLayout.distances(_inside.layout)
	eligible.sort_custom(func(a: int, b: int) -> bool:
		return a < b if is_equal_approx(distances[a], distances[b]) else distances[a] > distances[b])
	var depth := distances[eligible[0]] if not eligible.is_empty() else 0.0
	_place_overprint()
	var guarded: Array[int] = eligible if _inside.overprint_bed == null else rooms_near(_inside, eligible, _inside.overprint_bed.origin)
	if _rules.jackpot != null and not _place_jackpot(content, guarded): return false
	if not _rules.encounter_rates.is_empty() and not _place_encounters(distances, depth): return false
	_place_barrels()

	var order := _shuffled(eligible, _positions)
	var bands: Array[Array] = []
	for _band in _rules.loot_tables.size(): bands.append([])
	for index: int in order: bands[_rules.band(distances[index], depth)].append(index)
	for band in bands.size(): _place_band(band, bands[band])
	if _inside.profile_id == &"bunker": _place_statue(distances)
	return true


static func eligible_rooms(layout: Dictionary, profile: InteriorProfile) -> Array[int]:
	var eligible: Array[int] = []
	var rules := profile.content_rules
	for i in range(1, layout.rooms.size()):
		var definition := InteriorLayout.definition(layout, i, profile)
		if definition.role != &"ordinary": continue
		var size: Vector3 = definition.describe().bounds.size
		if minf(size.x, size.z) >= rules.minimum_room_width: eligible.append(i)
	return eligible


func _place_jackpot(content: Dictionary, rooms: Array[int]) -> bool:
	if rooms.is_empty(): return true
	var item := _place_item(_rules.jackpot.roll(_loot), _prefix + "cargo", rooms, true, false)
	if item == null: return false
	if item is OilBarrel:
		var fuel: Vector2 = item.scrap_yields[ItemNames.UNREFINED_FUEL]
		item.scrap_yields[ItemNames.UNREFINED_FUEL] = Vector2.ONE * fuel.y
	elif item.scene_file_path == "res://props/engine_upgraded.tscn":
		item.condition = _rules.jackpot_engine_condition
	content.cargo_id = item.persistent_id
	content.cargo_room = item.get_meta(&"initial_content_room")
	return true


func _place_band(band: int, rooms: Array) -> void:
	if rooms.is_empty(): return
	var base := _rules.supply_group_range
	var extra := _rules.extra_group_range
	var room_count := rooms.size()
	var groups := clampi(ceili(room_count / _rules.rooms_per_supply_group), base.x, base.y)
	groups += clampi(ceili(room_count / _rules.rooms_per_extra_group), extra.x, extra.y)
	var budget := roundi(groups * _rules.items_per_group[band] * _rules.supply_budget_scale * Difficulty.loot_scale())
	var stash_target := maxi(_rules.minimum_stashes[band], floori(room_count * _rules.stash_fraction))
	var stash_count := mini(stash_target, budget / 3)
	var covered := mini(ceili(room_count * _rules.room_coverage), budget - 2 * stash_count)
	var destinations: Array = rooms.slice(0, covered)
	for i in stash_count:
		destinations.append(rooms[i])
		destinations.append(rooms[i])
	for i in range(stash_count, covered):
		if destinations.size() == budget: break
		destinations.append(rooms[i])
	for i in range(covered, room_count):
		if destinations.size() == budget: break
		destinations.append(rooms[i])
	while destinations.size() < budget:
		destinations.append(rooms[destinations.size() % maxi(stash_count, 1)])
	var rolled: Array[PackedScene] = []
	for slot in budget: rolled.append(_rules.loot_tables[band].roll(_loot))
	for slot in budget:
		# Hand each destination the remaining item that suits its room best.
		var best := 0
		for i in rolled.size():
			if _fit(rolled[i], destinations[slot]) > _fit(rolled[best], destinations[slot]): best = i
		var scene: PackedScene = rolled.pop_at(best)
		var order := _rotated(rooms, rooms.find(destinations[slot]))
		if _fit(scene, destinations[slot]) == 0:
			var suited := order.filter(func(index: int) -> bool: return _fit(scene, index) > 0)
			order = suited + order.filter(func(index: int) -> bool: return index not in suited)
		_place_item(scene, _prefix + "band:%d:supply:%d" % [band, slot], order)


func _fit(scene: PackedScene, index: int) -> int:
	return _rules.room_fit(scene, _inside.rooms[index].room_id)


## The jackpot keeps its authored state (a full Large Capacity Battery); other loot is found used.
func _place_item(scene: PackedScene, identity: String, rooms: Array, floor_only := false, found := true) -> Item:
	var item := scene.instantiate() as Item
	var large := item.definition.is_large if item.definition != null else item.is_large
	var allow_furniture := not floor_only and not large and scene.resource_path not in ScavengeLoot.BULKY_SALVAGE
	for index: int in rooms:
		var pose: Variant = _placement.item_pose(index, item, allow_furniture)
		if pose == null: continue
		item.freeze = true
		_inside.entities.add_child(item)
		var state := item.capture_item_state()
		ItemState.set_identity(state, identity)
		item.restore_item_state(state)
		if found: item.apply_found_state(identity)
		item.global_transform = pose
		item.set_meta(&"initial_content_room", str(_inside.layout.rooms[index].id))
		_placement.reserve(pose, item.get_placement_bounds())
		return item
	item.free()
	return null


func encounter_opportunities(distances: Array[float], depth: float) -> Array[Dictionary]:
	var room_indices := range(1, _inside.rooms.size())
	var order := _shuffled(room_indices, _stream(0x454e454d))
	var rolls := _stream(0x524f4c4c)
	var limits := _rules.encounter_range
	var budget := clampi(_inside.rooms.size() / _rules.rooms_per_encounter, limits.x, limits.y)
	var result: Array[Dictionary] = []
	for slot in mini(budget, order.size()):
		var index: int = order[slot]
		var band := _rules.band(distances[index], depth)
		result.append({"room": index, "band": band, "success": rolls.randf() < _inside.monster_spawn_chance(_rules.encounter_rates[band])})
	return result


## The hunter of a whole bunker, rolled from its layout seed and effective spawn chance.
static func holds_overprint(layout: Dictionary, chance: float) -> bool:
	if chance <= 0.0 or InteriorLayout.floor_count(layout) < 2: return false
	var rng := RandomNumberGenerator.new()
	rng.seed = ("overprint:chance:%d" % int(layout.seed)).hash()
	return rng.randf() < chance


## Whether the one in this layout is already up when the player first comes in.
static func overprint_awake(layout: Dictionary, share: float) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("overprint:awake:%d" % int(layout.seed)).hash()
	return rng.randf() < share


## Nearest first, with the rooms on the point's own floor ahead of all others.
static func rooms_near(inside: Node3D, rooms: Array[int], point: Vector3) -> Array[int]:
	var level: int = inside.floor_at(point)
	var away := func(index: int) -> float:
		var at: Vector3 = inside.rooms[index].global_position
		return absi(inside.floor_at(at) - level) * 1000.0 + (at - point).slide(Vector3.UP).length()
	var result := rooms.duplicate()
	result.sort_custom(func(a: int, b: int) -> bool: return away.call(a) < away.call(b))
	return result


## It beds down before anything else is placed, so nothing ends up underneath it.
func _place_overprint() -> void:
	var pose: Variant = _inside.overprint_bed
	if pose == null: return
	var enemy: Overprint = load(Overprint.SCENE_PATH).instantiate()
	_add_enemy(enemy, _prefix + "enemy:overprint", pose)
	enemy.build(int(_inside.layout.seed))
	if _inside.overprint_starts_awake(): enemy.start_awake()
	_placement.reserve(pose, Overprint.BED)


## One roll per suitable room: whether a barrel stands there, and whether it is a Barrel Man.
func barrel_rolls() -> Array[Dictionary]:
	var rolls := _stream(0x4452554d)
	var result: Array[Dictionary] = []
	for index in range(1, _inside.rooms.size()):
		if _inside.rooms[index].room_id not in _rules.barrel_room_ids: continue
		# Draw both every time so one room's outcome never shifts the next.
		var present := rolls.randf() < _rules.barrel_chance
		var mimic: bool = rolls.randf() < _inside.monster_spawn_chance(_rules.barrel_man_chance)
		result.append({"room": index, "present": present, "mimic": present and mimic})
	return result


## A Barrel Man takes the exact pose its real barrel would have had. A room
## without a clear, reachable spot stays empty.
func _place_barrels() -> void:
	for roll in barrel_rolls():
		if not roll.present: continue
		var index: int = roll.room
		var barrel := _place_item(_rules.barrel_scene, _prefix + "barrel:%d" % index, [index], true)
		if barrel == null or not roll.mimic: continue
		var pose := barrel.global_transform.translated_local(barrel.get_floor_placement_origin())
		barrel.free()
		_add_enemy(_rules.barrel_man_scene.instantiate(), _prefix + "enemy:barrel:%d" % index, pose)


func _place_statue(distances: Array[float]) -> void:
	var roll := _stream(0x42524f4e)
	if roll.randf() >= _inside.monster_spawn_chance(_rules.bronze_statue_chance): return
	var entry := preload("res://world/instances/bunker_alarm_placement.gd").entrance_corridor(_inside)
	for i: int in _shuffled(range(1, _inside.rooms.size()), roll):
		if i in entry: continue
		var room: PoiRoom = _inside.rooms[i]
		if room.room_id != &"corridor_02" or distances[i] < _inside.noise.rules.entry_clearance or BunkerLighting.is_dark(room): continue
		if not InteriorLayout.used(_inside.layout, i, "east"): continue
		if not InteriorLayout.used(_inside.layout, i, "west") and not InteriorLayout.used(_inside.layout, i, "north"): continue
		if BunkerContent.patrol_neighbors(_inside.layout, i).size() < 2: continue
		if _inside.flood_in(i) != null or _inside.alarms.any(func(a): return a.watches(i)): continue
		var pose := room.global_transform
		if not _placement.can_approach(pose.origin, 0.25): continue
		# A clear strip to both ends, including the hand and overhead pot.
		if not _placement._clear(pose, AABB(Vector3(-0.52, 0.04, -4.2), Vector3(1.04, 2.1, 8.4))): continue
		if _inside.entities.get_children().any(func(a): return (a is Monster or a is BlackApparition or a is Overprint) and a.global_position.distance_to(pose.origin) < 10.0): continue
		_add_enemy(load(BronzeStatue.SCENE_PATH).instantiate(), _prefix + "statue", pose)
		return


func _place_encounters(distances: Array[float], depth: float) -> bool:
	var species := _stream(0x42415252)
	var opportunities := encounter_opportunities(distances, depth)
	var fallback := _shuffled(range(1, _inside.rooms.size()), _stream(0x454e454d))
	for slot in opportunities.size():
		var chance := opportunities[slot]
		if not chance.success: continue
		var band: int = chance.band
		var order: Array = [chance.room]
		order.append_array(fallback.filter(func(index: int) -> bool: return index != chance.room and _rules.band(distances[index], depth) == band))
		order.append_array(fallback.filter(func(index: int) -> bool: return _rules.band(distances[index], depth) != band))
		var weights := _rules.encounter_weights[band]
		var identity := _prefix + "enemy:%d" % slot
		var placed := false
		while weights.x + weights.y > 0:
			var kind := _roll_species(weights, species)
			if _place_enemy(identity, kind, order, slot):
				placed = true
				break
			weights[kind] = 0
		if not placed:
			push_error("Interior seed %d has no valid spawn for encounter %d" % [_inside.layout.seed, slot])
			return false
	return true


func _place_enemy(identity: String, kind: int, candidates: Array, slot: int) -> bool:
	var enemy := _rules.encounter_scenes[kind].instantiate() as CharacterBody3D
	var shape: CollisionShape3D = enemy.get_node("CollisionShape3D" if enemy is BlackApparition else "CollisionShape")
	var bounds: AABB = shape.transform * shape.shape.get_debug_mesh().get_aabb()
	for index: int in candidates:
		var room: PoiRoom = _inside.rooms[index]
		if not BunkerLighting.is_dark(room): continue
		var pose: Variant = _placement.floor_pose(index, bounds, Vector3.ZERO, true)
		if pose == null: continue
		_add_enemy(enemy, identity, pose)
		if enemy is Raker and _inside.profile_id == &"bunker":
			# Keep this draw independent of loot, encounter and pose selection.
			var behavior_rng := _stream(0x50415452 ^ slot)
			var patrol := -1
			if behavior_rng.randf() < _inside.noise.rules.patrol_share:
				var neighbors: Array[int] = _inside.patrol_neighbors(index, pose.origin)
				if not neighbors.is_empty(): patrol = neighbors[behavior_rng.randi_range(0, neighbors.size() - 1)]
			enemy.configure_bunker_behavior(_inside, index, patrol, patrol < 0)
		if enemy is BlackApparition: enemy.prepare_bunker_spawn()
		_placement.reserve(pose, bounds)
		return true
	enemy.free()
	return false


func _add_enemy(enemy: CharacterBody3D, identity: String, pose: Transform3D) -> void:
	# Raker initializes its movement target from its transform in _ready().
	enemy.transform = _inside.entities.global_transform.affine_inverse() * pose
	if enemy is Raker: BunkerContent.configure_monster(enemy)
	enemy.set_meta(&"bunker_actor_id", identity)
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	_inside.entities.add_child(enemy)


static func _roll_species(weights: Vector2i, rng: RandomNumberGenerator) -> int:
	return Species.APPARITION if rng.randi_range(1, weights.x + weights.y) <= weights.x else Species.RAKER


func _stream(salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_inside.layout.seed) ^ salt
	return rng


static func _shuffled(values: Array, rng: RandomNumberGenerator) -> Array:
	var result := values.duplicate()
	for i in range(result.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var value: Variant = result[i]
		result[i] = result[j]
		result[j] = value
	return result


static func _rotated(values: Array, offset: int) -> Array:
	var split := offset % maxi(values.size(), 1)
	return values.slice(split) + values.slice(0, split)
