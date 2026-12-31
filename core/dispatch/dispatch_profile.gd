extends Resource
class_name DispatchProfile
## Tuning for the supervisor's delivery quota and the relay station demands.
## Distances are metres in world XZ from the opening station; times are game hours.
const HOUR := 3600.0
const DAY := 86400.0

@export var quota_days := 3.0
## The countdown starts once the RV is this far from the last delivery point.
@export var leave_radius := 250.0
@export var warning_hours := 2.0
## From the authorized strike to the final one: three real minutes at the usual day length.
@export var strike_hours := 2.4
## Added once when a station listed as online turns out to be abandoned.
@export var stale_extension_hours := 12.0
## Added when a battery brings a station online. Only a delivery resets the quota.
@export var repair_extension_hours := 24.0
## Upper edges of the near and middle bands; beyond the last edge is far.
@export var band_edges := PackedFloat32Array([4000.0, 10000.0])
## Largest item count a station in each band asks for.
@export var band_counts := PackedInt32Array([1, 2, 3])
@export_range(0.0, 1.0) var online_share := 0.5
## Share of abandoned stations the supervisor still lists as online.
@export_range(0.0, 1.0) var stale_share := 0.25
## Recipe ids of the supplies a station may ask for. Each must fit the 0.5 m delivery tube, so no wheels.
@export var demand_recipes := PackedStringArray(["gasoline", "battery", "engine_repair_kit",
	"flashlight", "road_flare", "pistol_ammo", "bandage", "duct_tape", "tire_patch_kit"])
## Items a battery socket accepts to bring an abandoned station online.
@export var power_items := PackedStringArray(["Battery", "Large Capacity Battery"])
@export var list_size := 3
@export var list_radius := 8000.0

@export_group("Coverage")
## Metres around the opening station and every station on the air that no Slender Speaker enters. 0 turns the rule off.
@export var coverage_radius := 1500.0
## The supervisor's line weakens from this far inside the edge to this far beyond it.
@export var coverage_fade := Vector2(300.0, 900.0)
## How far back inside the edge the HUD regains its lost carrier, so walking along the edge cannot flicker it.
@export var link_margin := 25.0

@export_group("Reminders")
## A giant this close to the RV has one chance to be reported as a unit in working order.
@export var giant_range := 500.0
@export_range(0.0, 1.0) var giant_chance := 0.3333

@export_group("Rewards")
## Recipe ids the crafting station refuses until enough stations are supplied, in the order they open.
@export var unlocks := PackedStringArray(["battery_large", "engine_upgraded"])
## Stations repaired or delivered to for each unlock. One that is both counts once.
@export var unlock_every := 3
## Share of repaired stations that still hold a survey record of the sites around them.
@export_range(0.0, 1.0) var record_chance := 0.5
@export var record_sites := 3
@export var record_radius := 3000.0
## Share of recorded sites filed under the wrong kind.
@export_range(0.0, 1.0) var record_error := 0.2
## Share of deliveries answered with a weather forecast, and how far it looks ahead.
@export_range(0.0, 1.0) var forecast_chance := 0.5
@export var forecast_hours := 24.0

@export_group("Strike")
## Pairs run from the authorization to the final strike, in real seconds or metres.
@export var strike_beat := Vector2(0.71, 0.5)
## Seconds of acceleration, and seconds per pair at the top pace just before the whistle takes over.
@export_range(2.0, 7.0, 0.5) var strike_ramp := 4.5
@export_range(0.12, 0.3, 0.005) var strike_top_gap := 0.145
## Silent beats at the top pace between the alarm and the whistle.
@export_range(1, 4) var strike_rest := 2
## From one hit to the next.
@export var strike_interval := Vector2(18.0, 10.0)
## From target lock to the hit. Never shorter than the whistle, which needs a place to come from.
@export var strike_lead := Vector2(6.5, 4.0)
## Farthest a round is laid from where a player on foot is heading.
@export var strike_error := Vector2(12.0, 4.0)
## Rounds on a vehicle fall around it. Chance of a direct hit when parked, and from drive_hit_speed (m/s) up.
@export var drive_hit_chance := Vector2(0.5, 0.04)
@export var drive_hit_speed := 20.0
## Share of the misses that fall in front, and how far beyond the blast radius a miss stays from the hull.
@export_range(0.0, 1.0) var drive_front_share := 0.6
@export var drive_clearance := Vector2(1.0, 4.0)
## Metres from the hull within which a hit rocks a vehicle, and the speed (m/s) it gives one right beside it.
@export var shake_radius := 35.0
@export var shake_speed := 1.0
@export var first_round := 15.0
## From the start of the directional whistle to the hit.
@export var strike_whistle := Vector2(5.0, 3.0)
@export var final_lead := 7.0
@export_range(0.0, 1.0) var dud_share := 0.1667
## No round falls on a printing body, nor this long after it wakes.
@export var reprint_grace := 15.0
@export var blast_radius := 11.0
@export var player_full_damage_radius := 3.5
@export var player_damage := 140.0
@export var shell_full_damage_radius := 3.0
@export var shell_damage := 70.0
@export var engine_damage := 150.0
@export var equipment_damage := 70.0
@export var monster_damage := 150.0

func band(distance: float) -> int:
	for i in band_edges.size():
		if distance < band_edges[i]: return i
	return band_edges.size()

## Damage tuning in the form the shared blast resolver reads.
func blast() -> BarrelManSettings:
	var settings := BarrelManSettings.new()
	for key: StringName in [&"blast_radius", &"player_full_damage_radius", &"player_damage", &"shell_full_damage_radius", &"shell_damage", &"engine_damage"]:
		settings.set(key, get(key))
	settings.double_limb_radius = 1.5
	return settings

## Supplied stations a recipe waits for; 0 for one that is never locked.
func unlocked_at(recipe_id: String) -> int:
	return (unlocks.find(recipe_id) + 1) * unlock_every

func quota_seconds() -> float:
	return quota_days * DAY

## Item names of the whitelisted supplies whose recipes the player knows.
func demand_items(known_recipes: PackedStringArray, opening := false) -> PackedStringArray:
	var result := PackedStringArray()
	for id in demand_recipes:
		if id not in known_recipes: continue
		# Neither a repair part nor any possible item from the previous driver's box.
		if opening and id in ["gasoline", "engine_repair_kit", "flashlight", "road_flare", "bandage",
				"duct_tape", "recovery_jack", "chemical_lightstick", "painkillers", "canned_food", "energy_bar", "gas_can_empty"]: continue
		var recipe := RecipeCatalog.find(id)
		if recipe != null and (not opening or recipe.display_name not in power_items): result.append(recipe.display_name)
	return result
