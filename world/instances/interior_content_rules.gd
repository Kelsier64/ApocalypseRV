extends Resource
class_name InteriorContentRules
## Content tuning attached to an interior profile. Empty optional pools disable their feature.

@export var loot_tables: Array[LootTable] = []
@export var depth_cutoffs: PackedFloat32Array
@export var excluded_groups: Array[StringName] = []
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

@export var area_per_supply := 0.0
@export var area_supply_range := Vector2i.ZERO
@export var guaranteed_tables: Array[LootTable] = []
@export var fixed_room_ids: Array[StringName] = []
@export var fixed_item: PackedScene
@export var jackpot: LootTable
@export var jackpot_engine_condition := 70.0

@export var encounter_rates: PackedFloat32Array
## Weight order is Black Apparition, Barrel Man, Raker.
@export var encounter_weights: Array[Vector3i] = []
@export var encounter_scenes: Array[PackedScene] = []
@export var rooms_per_encounter := 0
@export var encounter_range := Vector2i.ZERO


func band(distance: float, max_distance: float) -> int:
	for i in depth_cutoffs.size():
		if distance < max_distance * depth_cutoffs[i]: return i
	return depth_cutoffs.size()
