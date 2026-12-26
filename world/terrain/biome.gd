extends Resource
class_name Biome
## One ecological recipe, independent of terrain shape. A native biome carries
## the former tables of one landform and grows wherever that landform does. An
## alternative biome replaces natives on compatible landforms in whole patches.

@export var id: StringName
@export var display_name := ""
## TerrainLandforms.KINDS index this biome is native to, or -1 for an alternative.
@export_range(-1, 5) var native_landform := -1

@export_group("Suitability")
## Alternative patch weights per landform (meadow, cliff, wetland, ridge,
## canyon, basin), relative to the native biome's weight of 1.
@export var landforms := PackedFloat32Array([0, 0, 0, 0, 0, 0])
## Allowed in the opening region around the start.
@export var opening := true
## Forest variants compete for land left after permanent ground cover.
@export var woodland := false
## Multipliers at the dry and wet ends of the regional climate.
@export var climate_weight := Vector2.ONE

@export_group("Surface")
## 0 keeps the landform ground colour; 1 paints the soil colours below.
@export_range(0.0, 1.0) var surface := 0.0
## Ground colour per EnvironmentField.Soil (loam, sand, gravel, peat, ash).
@export var soil_colors := PackedColorArray([Color("74754e"), Color("b8ab8a"), Color("8e8676"), Color("3f4a3a"), Color("48433d")])
## Multiplies the environment's soil weights before normalising.
@export var soil_bias := PackedFloat32Array([1, 1, 1, 1, 1])
## Rock exposure and dampness for the terrain shader.
@export_range(0.0, 1.0) var rock := 0.1
@export_range(0.0, 1.0) var moisture := 0.25

## Fraction of the ground permanently covered in wind-blown sand.
@export_range(0.0, 1.0) var sand_cover := 0.0
@export_range(0.0, 1.0) var ash_cover := 0.0

@export_group("Atmosphere")
@export var dust_color := Color("a8946a")
## Fraction of wind blocked by foliage before the shelter scale.
@export_range(0.0, 1.0) var canopy := 0.16
@export_range(0.0, 1.0) var dry_haze := 0.0
## Extra creaks from leafless stands.
@export_range(0.0, 1.0) var deadwood := 0.0
## The encounter still needs fog, standing trunks and a clear spawn.
@export var speaker_habitat := false

@export_group("Trees")
## Chance that an 8 m lattice point holds a trunk, in open ground and full cover.
@export var tree_density := Vector2(0.008, 0.23)
## Pool entries: a species, its share and a health split per TreeSpecies.Health.
@export var species: Array[TreeSpecies] = []
@export var species_weights := PackedFloat32Array()
@export var health: Array[PackedFloat32Array] = []
## Cap on living skeletons per species, which bounds MultiMesh batches.
@export_range(1, 4) var living_variants := 2
## 0 spaces trees evenly; 1 grows most of them in clusters around a parent.
@export_range(0.0, 1.0) var cluster := 0.35
## Pull candidates toward planting rows and suppress wild satellites.
@export_range(0.0, 1.0) var row_alignment := 0.0
@export var height_scale := 1.0
## Spread of tree density between neighbouring stands.
@export_range(0.0, 1.0) var stand_contrast := 0.5
## Chance that a dense stand opens one or two clearings.
@export_range(0.0, 1.0) var clearings := 0.4
## Maximum lean of upright trees, in degrees.
@export var lean_degrees := 3.0

@export_group("Understory")
## Woody shrub chance between the trunks.
@export var understory := 0.2
## Suitability for stands of grass taller than a person (GrassStands); 0 grows none.
@export_range(0.0, 1.0) var tall_grass_stands := 0.0
## ScatterCatalog layer id to placement multiplier. Missing layers do not grow.
@export var scatter := {}

@export_group("Features")
@export var pond_chance := 0.4
@export var field_chance := 0.5
@export var fields := PackedStringArray(["ruin"])

func scatter_weight(layer: StringName) -> float:
	return float(scatter.get(layer, 0.0))
