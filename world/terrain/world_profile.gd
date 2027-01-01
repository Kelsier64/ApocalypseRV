extends Resource
class_name WorldProfile
## The only generation the game builds and the only one a checkpoint may carry.
## Distances are in metres. The open world is a function of seed, these settings
## and per-domain content versions. `generation_version` only gates checkpoints.
const CURRENT_GENERATION := 39
const OPENING_SHELTERS := ["relay", "starting_shelter"]
@export var generation_version: int = CURRENT_GENERATION
var chunk_length: float = 150.0
var terrain_step: float = 3.0
## Square streaming window of (2r + 1)^2 tiles around the anchor.
@export_range(1, 4) var stream_radius := 2
@export_range(1200, 3000, 150) var region_size := 1200
@export_range(2, 5) var relay_group_side := 3
@export_range(0.0, 1.0) var wilderness_share := 0.5
@export_range(0.0, 1.0) var trunk_share := 0.43
## Targets per square kilometre. Roadside and spur share the connected budget.
@export_range(0, 8) var connected_density := 1.8
@export_range(0, 8) var wild_density := 0.85
@export var biome_tag := "temperate"
@export var decoration_density: float = 1.0
@export var opening_shelter: String = "relay"

func opening_shelter_id() -> String:
	return opening_shelter

## A staged world may supply its own two relay regions.
func opening_pair() -> Array[Vector2i]:
	return []

## The building seed of a relay station, or -1 for the one the world deals. A staged scene may override it.
func relay_seed(_region: Vector2i) -> int:
	return -1

## Metres from a relay station's door to the end of its road, or -1 for the seed's own roll. A staged scene may override it.
func relay_walk(_region: Vector2i) -> float:
	return -1.0

## Whether a station keeps the instanced ground floor, as the opening one does. A staged scene may ask for it.
func relay_instanced(_region: Vector2i) -> bool:
	return false

## A staged scene may pick a station's fence lines across the way in ("fences"), "hedgehogs", power "line", the
## old "front" of trenches and mines, tall grass for "cover" and the number of "wrecks".
## RelayMix deals what it leaves out.
func relay_perimeter(_region: Vector2i) -> Dictionary:
	return {}

## Whether clusters of wrecks narrow or close roads. Paused in play; a method, because the checkpoint stores every variable.
func road_blockades() -> bool:
	return false

## Seed-independent bounds for a loaded world and a checkpoint profile.
func validation_error() -> String:
	if generation_version != CURRENT_GENERATION:
		return "generation_version (%d, expected %d)" % [generation_version, CURRENT_GENERATION]
	if stream_radius < 1 or stream_radius > 4:
		return "stream_radius (expected 1 to 4 tiles)"
	if region_size < 1200 or region_size > 3000 or relay_group_side < 2 or relay_group_side > 5:
		return "region_size (expected regions of 1200 to 3000 metres and relay groups of 2 to 5 regions per side)"
	if opening_shelter_id() == "relay" and region_size > SignalSurvey.RANGE:
		return "region_size (relay regions must fit the abandoned beacon range)"
	if not (wilderness_share >= 0 and wilderness_share <= 1 and trunk_share >= 0 and trunk_share <= 1):
		return "wilderness_share (invalid regional road shares)"
	if not (connected_density >= 0 and connected_density <= 8 and wild_density >= 0 and wild_density <= 8):
		return "connected_density (invalid site density)"
	if not (decoration_density >= 0 and decoration_density <= 10):
		return "decoration_density (expected 0 to 10)"
	if opening_shelter_id() not in OPENING_SHELTERS:
		return "opening_shelter (unknown site %s)" % opening_shelter_id()
	return ""
