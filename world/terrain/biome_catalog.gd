extends RefCounted
class_name BiomeCatalog
## Ordered biome resources. Natives come first, at their landform's index, so
## index k of the catalog is the native biome of TerrainLandforms.KINDS[k].
## Load once on the main thread (WorldGenerator does) before planners run on workers.
const PATHS := [
	"res://world/terrain/biomes/grassland.tres",
	"res://world/terrain/biomes/cliff_pinewood.tres",
	"res://world/terrain/biomes/marsh.tres",
	"res://world/terrain/biomes/ridge_pinewood.tres",
	"res://world/terrain/biomes/canyon_scrub.tres",
	"res://world/terrain/biomes/mixed_forest.tres",
	"res://world/terrain/biomes/sand_deadwood.tres",
	"res://world/terrain/biomes/burnt_forest.tres",
	"res://world/terrain/biomes/plantation.tres",
	"res://world/terrain/biomes/dense_conifers.tres",
	"res://world/terrain/biomes/birch_grove.tres",
]
## Distinct tree meshes one biome may produce; bounds MultiMesh batches per cell.
const MAX_MESHES := 8
static var _biomes: Array[Biome] = []
static var _species: Array[TreeSpecies] = []
static var _alternatives: Array = []

static func biomes() -> Array[Biome]:
	if not _biomes.is_empty(): return _biomes
	var loaded: Array[Biome] = []
	var species: Array[TreeSpecies] = []
	for path: String in PATHS:
		var biome := load(path) as Biome
		assert(biome != null, "Missing biome " + path)
		loaded.append(biome)
		for entry in biome.species:
			if entry not in species: species.append(entry)
	var alternatives := []
	for kind in TerrainLandforms.KINDS.size():
		var list := PackedInt32Array()
		for index in range(TerrainLandforms.KINDS.size(), loaded.size()):
			if loaded[index].landforms[kind] > 0.0: list.append(index)
		alternatives.append(list)
	_species = species
	_alternatives = alternatives
	_biomes = loaded
	return _biomes

static func species() -> Array[TreeSpecies]:
	biomes()
	return _species

static func index_of(id: StringName) -> int:
	var list := biomes()
	for index in list.size():
		if list[index].id == id: return index
	return -1

## Alternative biome indices that may replace the native of a landform.
static func alternatives(landform: int) -> PackedInt32Array:
	biomes()
	return _alternatives[landform]

## Encodes species, health and skeleton in one stable mesh kind.
static func mesh_kind(species_index: int, health: int, variant: int) -> int:
	if health == TreeSpecies.Health.HALF_BURIED: health = TreeSpecies.Health.DEAD
	if health != TreeSpecies.Health.LIVING: variant = 0
	return species_index * 64 + health * 8 + variant

static func kind_species(kind: int) -> TreeSpecies:
	return species()[kind >> 6]

static func kind_health(kind: int) -> int:
	return (kind >> 3) & 7

static func kind_variant(kind: int) -> int:
	return kind & 7

## Every mesh kind a biome can produce.
static func meshes(biome: Biome) -> PackedInt32Array:
	var result := PackedInt32Array()
	for entry in biome.species.size():
		var tree := biome.species[entry]
		var index := species().find(tree)
		var split: PackedFloat32Array = biome.health[entry]
		for health in split.size():
			if split[health] <= 0.0: continue
			var count := mini(tree.variants, biome.living_variants) if health == TreeSpecies.Health.LIVING else 1
			for variant in count:
				var kind := mesh_kind(index, health, variant)
				if kind not in result: result.append(kind)
	return result
