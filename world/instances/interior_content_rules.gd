extends Resource
class_name InteriorContentRules
## Content tuning attached to an interior profile. Empty optional pools disable their feature.

@export var loot_tables: Array[LootTable] = []
@export var depth_cutoffs: PackedFloat32Array
@export var minimum_room_width := 0.0

@export var rooms_per_supply_group := 0.0
@export var supply_group_range := Vector2i.ZERO
@export var rooms_per_extra_group := 0.0
@export var extra_group_range := Vector2i.ZERO
@export var items_per_group: PackedInt32Array
@export var supply_budget_scale := 1.0
@export var room_coverage := 0.0
@export var stash_fraction := 0.0
@export var minimum_stashes: PackedInt32Array
## Supply groups by item scene name, and the groups each room id favours. Rolled
## items are matched to rooms by these, so the tables alone set what a site holds.
@export var item_groups: Dictionary[StringName, PackedStringArray] = {}
@export var room_groups: Dictionary[StringName, PackedStringArray] = {}

## The floors of relay stations roll by area. The fixed item stands in a services room.
@export var area_per_supply := 0.0
@export var guaranteed_tables: Array[LootTable] = []
@export var fixed_item: PackedScene
@export var jackpot: LootTable
@export var jackpot_engine_condition := 70.0

@export var encounter_rates: PackedFloat32Array
## Weight order is Black Apparition, Raker.
@export var encounter_weights: Array[Vector2i] = []
@export var encounter_scenes: Array[PackedScene] = []
@export var rooms_per_encounter := 0
@export var encounter_range := Vector2i.ZERO

## Each listed room rolls once for a single Oil Barrel, which may be a Barrel Man instead.
@export var barrel_room_ids: Array[StringName] = []
@export_range(0.0, 1.0) var barrel_chance := 0.0
@export_range(0.0, 1.0) var barrel_man_chance := 0.0
@export var barrel_scene: PackedScene
@export var barrel_man_scene: PackedScene

## Roll once, then skip bunkers without a suitable illuminated corridor.
@export_range(0.0, 1.0) var bronze_statue_chance := 0.0

## Chance that an interior of two floors or more holds the Overprint, never more than one.
@export_range(0.0, 1.0) var overprint_chance := 0.0
## Share of those that are up and wandering before the first visit instead of asleep in bed.
@export_range(0.0, 1.0) var overprint_awake_share := 0.0


## 2 when the room is meant for the item, 0 when it belongs elsewhere, 1 when neutral.
func room_fit(scene: PackedScene, room_id: StringName) -> int:
	if not room_groups.has(room_id): return 1
	var item := scene.resource_path.get_file().get_basename()
	var neutral := true
	for group: StringName in item_groups:
		if item not in item_groups[group]: continue
		if group in room_groups[room_id]: return 2
		neutral = false
	return 1 if neutral else 0


func band(distance: float, max_distance: float) -> int:
	for i in depth_cutoffs.size():
		if distance < max_distance * depth_cutoffs[i]: return i
	return depth_cutoffs.size()
