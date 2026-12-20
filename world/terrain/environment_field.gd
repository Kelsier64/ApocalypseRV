extends RefCounted
class_name EnvironmentField
## Continuous growing conditions at world (x, z): humidity, soil weights and
## disturbance. Pure functions of the seed and position. Noise seeds use their
## own region domains, so adding this layer moves no terrain, road or site.
enum Soil { LOAM, SAND, GRAVEL, PEAT, ASH }
const SOIL_NAMES := ["loam", "sand", "gravel", "peat", "ash"]
enum Disturbance { FIRE, BLIGHT, LOGGING }

var regions: RegionPlanner
var _grain := FastNoiseLite.new()
var _sand := FastNoiseLite.new()
var _stone := FastNoiseLite.new()
var _fire := FastNoiseLite.new()
var _blight := FastNoiseLite.new()
var _logging := FastNoiseLite.new()

class Sample:
	var humidity := 0.0
	## Weights indexed by Soil. They sum to one.
	var soil := PackedFloat32Array([1, 0, 0, 0, 0])
	## Fire, blight and logging, each from 0 (none) to 1 (severe).
	var disturbance := Vector3.ZERO
	var paint := Color(0, 0, 0, 0)

	## CUSTOM2 carries the four non-loam fractions. Loam is the remainder.
	func channels() -> Color:
		return Color(soil[Soil.SAND], soil[Soil.GRAVEL], soil[Soil.PEAT], soil[Soil.ASH])

	## Each recipe normalises its own soil before blending. Permanent sand
	## can cover wet basin ground even when the natural sand weight is zero.
	func apply_biomes(biome: BiomeMap.BiomeBlend) -> void:
		var list := BiomeCatalog.biomes()
		var base := soil
		soil = PackedFloat32Array([0, 0, 0, 0, 0])
		for i in biome.ids.size():
			var entry := list[biome.ids[i]]
			var total := 0.0
			for j in base.size(): total += base[j] * entry.soil_bias[j]
			var share := biome.weights[i]
			var scale := (1.0 - entry.sand_cover - entry.ash_cover) / maxf(total, 0.0001)
			for j in base.size():
				var weight := base[j] * entry.soil_bias[j] * scale
				if j == Soil.SAND: weight += entry.sand_cover
				if j == Soil.ASH: weight += entry.ash_cover
				soil[j] += share * weight
				if entry.surface > 0.0:
					paint += entry.soil_colors[j] * (weight * share * entry.surface)
		if paint.a > 0.0:
			var alpha := paint.a
			paint /= alpha
			paint.a = alpha

func _init(planner: RegionPlanner) -> void:
	regions = planner
	var layers := [_grain, _sand, _stone, _fire, _blight, _logging]
	var domains := ["env_grain", "env_sand", "env_stone", "env_fire", "env_blight", "env_logging"]
	var frequencies := [0.0045, 0.0011, 0.006, 0.0007, 0.0009, 0.0013]
	for i in layers.size():
		var layer: FastNoiseLite = layers[i]
		layer.seed = planner.rng(Vector2i.ZERO, domains[i]).randi()
		layer.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		layer.frequency = frequencies[i]
		layer.fractal_octaves = 2

## 0 (arid) to 1 (waterlogged): regional moisture with local grain.
func humidity(p: Vector2) -> float:
	return smoothstep(-0.55, 0.58, regions.moisture(p) + _grain.get_noise_2dv(p) * 0.15)

func disturbance(p: Vector2) -> Vector3:
	return Vector3(smoothstep(0.42, 0.78, _fire.get_noise_2dv(p)),
		smoothstep(0.48, 0.82, _blight.get_noise_2dv(p)),
		smoothstep(0.50, 0.85, _logging.get_noise_2dv(p)))

func sample(p: Vector2) -> Sample:
	var result := Sample.new()
	result.humidity = humidity(p)
	result.disturbance = disturbance(p)
	var dry := 1.0 - result.humidity
	var sand := smoothstep(-0.25, 0.55, _sand.get_noise_2dv(p)) * smoothstep(0.25, 0.8, dry)
	var gravel := 0.35 * smoothstep(0.1, 0.7, _stone.get_noise_2dv(p))
	var peat := smoothstep(0.62, 0.95, result.humidity)
	var ash := result.disturbance.x * 0.8
	var loam := maxf(0.05, 1.0 - sand - gravel - peat - ash)
	var total := loam + sand + gravel + peat + ash
	result.soil = PackedFloat32Array([loam / total, sand / total, gravel / total, peat / total, ash / total])
	return result
