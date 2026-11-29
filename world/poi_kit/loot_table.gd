@tool
extends Resource
class_name LootTable

@export var tier_weights := Vector3i(75, 22, 3)
@export var common: Array[PackedScene] = []
@export var uncommon: Array[PackedScene] = []
@export var rare: Array[PackedScene] = []

func roll(rng: RandomNumberGenerator, exclude_paths: Array = []) -> PackedScene:
	var tiers := [common, uncommon, rare]
	var weights := Vector3i.ZERO
	for i in tiers.size():
		if not exclude_paths.is_empty():
			tiers[i] = tiers[i].filter(func(scene: PackedScene) -> bool: return scene.resource_path not in exclude_paths)
		if not tiers[i].is_empty(): weights[i] = tier_weights[i]
	var total := weights.x + weights.y + weights.z
	if total <= 0: return null
	var roll := rng.randi_range(1, total)
	for i in tiers.size():
		roll -= weights[i]
		if roll <= 0:
			return tiers[i][rng.randi_range(0, tiers[i].size() - 1)]
	return null

func scenes() -> Array[PackedScene]:
	return common + uncommon + rare

func validation_error() -> String:
	if scenes().is_empty() or scenes().has(null): return "needs valid scenes"
	for i in 3:
		if tier_weights[i] <= 0: return "needs positive tier weights"
	return ""
