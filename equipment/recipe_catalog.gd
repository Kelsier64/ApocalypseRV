extends RefCounted
class_name RecipeCatalog

static func all() -> Array[RecipeDefinition]:
	return [preload("res://equipment/engine_standard_recipe.tres"), preload("res://equipment/engine_upgraded_recipe.tres"), preload("res://equipment/engine_repair_kit_recipe.tres"), preload("res://equipment/gasoline_recipe.tres"), preload("res://equipment/battery_recipe.tres"), preload("res://equipment/battery_large_recipe.tres"), preload("res://equipment/wheel_recipe.tres"), preload("res://equipment/recovery_jack_recipe.tres"), preload("res://equipment/recovery_winch_recipe.tres"), preload("res://equipment/ground_anchor_recipe.tres"), preload("res://equipment/printed_player_recipe.tres"), preload("res://equipment/flashlight_recipe.tres"), preload("res://equipment/electronic_compass_recipe.tres"), preload("res://equipment/pistol_recipe.tres"), preload("res://equipment/pistol_ammo_recipe.tres"), preload("res://equipment/bed_recipe.tres"), preload("res://equipment/rest_chair_recipe.tres"), preload("res://equipment/field_terminal_recipe.tres"), preload("res://equipment/dispatch_speaker_recipe.tres"), preload("res://equipment/dispatch_screen_recipe.tres"), preload("res://equipment/bandage_recipe.tres"), preload("res://equipment/road_flare_recipe.tres"), preload("res://equipment/duct_tape_recipe.tres"), preload("res://equipment/tire_patch_kit_recipe.tres"), preload("res://equipment/plant_pot_recipe.tres"), preload("res://equipment/charging_dock_recipe.tres")]

static func find(id: String) -> RecipeDefinition:
	for recipe in all():
		if recipe.recipe_id == id or recipe.display_name == id:
			return recipe
	return null

static func display_data() -> Dictionary:
	var result := {}
	for recipe in all():
		result[recipe.display_name] = {"id": recipe.recipe_id, "scene": recipe.scene_path, "costs": recipe.costs, "power": recipe.power_cost}
	return result
