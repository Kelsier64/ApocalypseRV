@tool
extends Marker3D
class_name PoiLootPoint
## An authoring marker only: loading a room NEVER spawns or rerolls loot.
## The instance owner snapshots remaining actors; reentry never rerolls markers.

@export var point_id: StringName = &""
@export var category: StringName = &"metal"
@export_range(0.0, 1.0) var spawn_chance: float = 0.7
@export var candidates: Array[PackedScene] = []
@export var loot_table: LootTable
## Keeps the authored chance on every difficulty. A certain point with its own candidates does too.
@export var guaranteed := false
## Offset from the ordinary placement to a clear floor patch for bulky salvage.
@export var large_salvage_floor_offset := Vector3.INF

func roll_scene(rng: RandomNumberGenerator) -> PackedScene:
	if rng == null: return null
	var roll := rng.randf()
	var chance := effective_chance()
	if chance < 1.0 and roll >= chance: return null
	if loot_table != null: return loot_table.roll(rng)
	if candidates.is_empty(): return null
	return candidates[rng.randi_range(0, candidates.size() - 1)]

## The authored chance scaled by difficulty.
func effective_chance() -> float:
	if guaranteed or (loot_table == null and spawn_chance >= 1.0): return spawn_chance
	return Difficulty.loot_chance(spawn_chance)

func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if point_id.is_empty():
		errors.append("Loot point needs a stable ID: " + str(name))
	if loot_table != null:
		var error := loot_table.validation_error()
		if not error.is_empty(): errors.append("Loot table %s: %s" % [error, name])
	elif candidates.is_empty() or candidates.has(null):
		errors.append("Loot point needs valid candidate scenes: " + str(name))
	return errors
