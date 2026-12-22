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
@export var strike_interval_hours := 1.0
@export var max_strike_level := 4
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

func band(distance: float) -> int:
	for i in band_edges.size():
		if distance < band_edges[i]: return i
	return band_edges.size()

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
