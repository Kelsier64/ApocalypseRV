extends Resource
class_name WorldProfile
## The only generation the game builds and the only one a checkpoint may carry.
const CURRENT_GENERATION := 20
@export var generation_version: int = CURRENT_GENERATION
## All distances are metres. Determinism includes the generation version.
var chunk_length: float = 150.0
var terrain_half_width: float = 500.0
var terrain_step: float = 3.0
@export var road_width: float = 15.0
@export var narrow_width: float = 10.0
@export var road_shoulder: float = 14.0
@export var max_grade: float = 0.12
# Road crossfall is currently zero (below the 3% design ceiling).
var max_crossfall: float = 0.03
@export var min_turn_radius: float = 36.0
@export var region_length: float = 900.0
@export var region_transition: float = 240.0
@export var stop_spacing: float = 450.0
@export var stop_jitter: float = 75.0
var parking_size := Vector2(12.0, 24.0)
@export var decoration_density: float = 1.0
@export var chunks_ahead: int = 3
@export var chunks_behind: int = 2
@export var opening_shelter: String = "orientation_shelter"

func opening_shelter_id() -> String:
	return opening_shelter

func road_earthwork_width() -> float:
	return clampf(road_shoulder, 8.0, 18.0)

## Seed-independent bounds for a loaded world. Pure field fixtures may use
## smaller strips when they substitute their own road or sites.
func validation_error() -> String:
	var opening_id := opening_shelter_id()
	if POIConfig.definition(StringName(opening_id)) == null:
		return "opening_shelter (unknown site %s)" % opening_id
	var opening_radius := WalkInSites.footprint_radius(opening_id)
	var major_radius := WalkInSites.footprint_radius(WorldField.MAJOR_WALK_IN_ID)
	var roadside_radius := major_radius
	for id: String in ExplorationSite.TYPES + MinorSites.definition_ids() + ["mile_end"]:
		roadside_radius = maxf(roadside_radius, WalkInSites.footprint_radius(id))
	var road_reach := maxf(road_width * TerrainRoute.WIDE_WIDTH_SCALE, narrow_width * TerrainRoute.NARROW_WIDTH_SCALE) * 0.5
	road_reach += maxf(road_earthwork_width(), TerrainCrossings.ROAD_EDGE_FLARE)
	var routed_reach := TerrainRoute.MAX_DEVIATION + maxf(road_reach, roadside_radius)
	var minimum_width := maxf(OffroadSites.MAX_SITE_X, maxf(opening_radius, routed_reach))
	if not is_finite(terrain_half_width) or terrain_half_width < minimum_width:
		return "terrain_half_width (%.1f m, requires at least %.1f m for the road and site footprints)" % [terrain_half_width, minimum_width]
	if not is_finite(stop_jitter) or stop_jitter < 0.0:
		return "stop_jitter (requires a finite, nonnegative distance)"
	var first_gap := stop_spacing - stop_jitter - WorldField.OPENING_STATION
	var recurring_gap := stop_spacing * WorldField.STOP_CYCLE - 2.0 * stop_jitter
	if not is_finite(stop_spacing) or first_gap < opening_radius + major_radius or recurring_gap < 2.0 * major_radius:
		return "stop_spacing (%.1f m with %.1f m jitter allows major walk-in footprints to overlap)" % [stop_spacing, stop_jitter]
	return ""
