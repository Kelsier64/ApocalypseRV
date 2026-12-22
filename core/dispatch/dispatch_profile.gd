extends Resource
class_name DispatchProfile
## Tuning for the supervisor's delivery quota and the relay station demands.
## Distances are metres in world XZ from the opening shelter; times are game hours.
enum Reward { COMMENDATION, INTEL, RECIPE }
const HOUR := 3600.0
const DAY := 86400.0

@export var quota_days := 3.0
## The countdown starts once the RV is this far from the last delivery point.
@export var leave_radius := 250.0
@export var warning_hours := 2.0
## From the authorized strike to the final one: three real minutes at the usual day length.
@export var strike_hours := 3.6
## Added once when a station listed as online turns out to be abandoned.
@export var stale_extension_hours := 12.0
## Upper edges of the near and middle bands; beyond the last edge is far.
@export var band_edges := PackedFloat32Array([4000.0, 10000.0])
## Largest item count a station in each band asks for.
@export var band_counts := PackedInt32Array([1, 2, 3])
@export var band_rewards := PackedInt32Array([Reward.COMMENDATION, Reward.INTEL, Reward.RECIPE])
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
## The relay nearest the opening within this radius starts abandoned.
@export var tutorial_radius := 6000.0

@export_group("Strike")
## Pairs run from the authorization to the final strike, in real seconds or metres.
@export var strike_beat := Vector2(0.71, 0.5)
## Seconds to accelerate, seconds at high speed before the whistle, and seconds per fast pair.
@export_range(1.0, 5.0, 0.5) var strike_ramp := 3.0
@export_range(1.0, 7.0, 0.5) var strike_fast_advance := 5.0
@export_range(0.33, 0.48, 0.01) var strike_fast_gap := 0.36
## From one hit to the next.
@export var strike_interval := Vector2(40.0, 15.0)
## From target lock to the hit.
@export var strike_lead := Vector2(10.0, 5.0)
## Farthest a round is laid from where the player is heading.
@export var strike_error := Vector2(25.0, 5.0)
@export var first_round := 20.0
## Delay before the directional flight sound joins the body alarm.
@export var strike_quiet := 2.0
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

func quota_seconds() -> float:
	return quota_days * DAY

## Item names of the whitelisted supplies whose recipes the player knows.
func demand_items(known_recipes: PackedStringArray) -> PackedStringArray:
	var result := PackedStringArray()
	for id in demand_recipes:
		if id not in known_recipes: continue
		var recipe := RecipeCatalog.find(id)
		if recipe != null: result.append(recipe.display_name)
	return result
