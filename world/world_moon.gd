extends RefCounted
class_name WorldMoon
## The moon and the broken cloud that drifts across it. Presentation only: it reads
## the clock, weather and wind, draws from no RNG and is never saved. How cloudy a
## night is comes from hashing the world seed with the night's number.
## MoonSky draws the same cloud field that decides the light here, so a player who
## sees a cloud coming toward the moon also sees the dark coming.
const CLOUD_SIZE := 128
## Side of one repeat of the cloud field, in sky-plane units (horizontal over vertical).
const CLOUD_TILE := 6.0
## Flattens the sky plane near the horizon, so clouds there do not shrink to noise.
const PLANE_LIFT := 0.2
## The light averages the cloud over this many radians around the disc.
const DISC_SPREAD := 0.05
## Compatibility shows a light this dim about ten times darker than Forward+ does
## (measured on the road from the driver's seat), so its moonlight is raised to match.
const COMPATIBILITY_GAIN := 10.0
const _COVER_SALT := 0x4d4f4f4e
const _DRIFT_SALT := 0x434c4f55

static var _field := PackedFloat32Array()
static var _texture: ImageTexture

## Playground hook: 0 (bare sky) to 1 (closed); negative follows the night and weather.
var override_cover := -1.0
var world_seed := 0
## Share of the sky under cloud now; past 1 the cover has no gaps.
var cover := 1.0
var drift := Vector2.ZERO
## 0 to 1: how much of the moon's light gets past the clouds, eased over time.
var gap := 0.0
## 0 to 1: how high the moon is and how far rain, fog and dust let it through.
var strength := 0.0
var _night := -1
var _last_seconds := 0.0
var _settling := true


func initialize(seed_value: int) -> void:
	world_seed = seed_value
	_night = -1
	_settling = true


## After a jump in time: the next update starts from the night's own clouds and takes
## their light at once.
func settle() -> void:
	_settling = true


## Opposite the sun: up through the night, highest at midnight.
static func direction(sun_direction: Vector3) -> Vector3:
	return -sun_direction


## The hours after midnight belong to the evening before.
static func night_of(seconds: float) -> int:
	return floori(seconds / WorldClock.DAY_SECONDS - 0.5)


## Cloudiness of a night, 0 to 1, the same for every visit to that night.
static func night_roll(seed_value: int, night: int) -> float:
	return WorldWind.roll(seed_value, night, _COVER_SALT)


## Rain and weather fog close the sky, whatever the night rolled.
static func cover_for(profile: WorldAtmosphereProfile, roll: float, conditions: Vector3) -> float:
	var clear := lerpf(profile.moon_clear_cover.x, profile.moon_clear_cover.y, roll)
	var overcast := lerpf(profile.moon_overcast_cover.x, profile.moon_overcast_cover.y, roll)
	return lerpf(overcast, clear, clampf(conditions.x, 0.0, 1.0)) + (1.0 - _weather_share(conditions))


static func _weather_share(conditions: Vector3) -> float:
	return (1.0 - clampf(conditions.y, 0.0, 1.0)) * (1.0 - clampf(conditions.z / WorldWeather.FOG_LIGHT, 0.0, 1.0))


## How far the moon reaches the ground through an open gap. None in light fog or
## light rain, so moonlight never lengthens the view in either.
static func strength_for(profile: WorldAtmosphereProfile, elevation: float, conditions: Vector3, dust: float) -> float:
	return smoothstep(0.04, 0.34, elevation) * _weather_share(conditions) * (1.0 - clampf(dust, 0.0, 1.0) * profile.dust_sun_dimming)


func light() -> float:
	return gap * strength


func light_energy(profile: WorldAtmosphereProfile) -> float:
	var gain := COMPATIBILITY_GAIN if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0
	return profile.moon_energy * light() * gain


func update(profile: WorldAtmosphereProfile, seconds: float, sun_direction: Vector3, conditions: Vector3, wind: WorldWind, dust: float, real_delta: float) -> void:
	var night := night_of(seconds)
	if night != _night or _settling:
		_night = night
		drift = Vector2(WorldWind.roll(world_seed, night, _DRIFT_SALT), WorldWind.roll(world_seed, night, _DRIFT_SALT + 1)) * CLOUD_TILE
	else:
		var heading := wind.direction(seconds)
		drift += Vector2(heading.x, heading.z) * (profile.moon_drift_floor + profile.moon_drift_share * wind.mean_speed()) * maxf(seconds - _last_seconds, 0.0) / WorldClock.HOUR_SECONDS
		drift = drift.posmod(CLOUD_TILE)
	_last_seconds = seconds
	cover = override_cover * (1.0 + profile.moon_cloud_softness) if override_cover >= 0.0 else cover_for(profile, night_roll(world_seed, night), conditions)
	var moon := direction(sun_direction)
	strength = strength_for(profile, moon.y, conditions, dust) if profile.moon_enabled else 0.0
	var open := gap_at(profile, moon)
	gap = open if _settling else move_toward(gap, open, real_delta / maxf(profile.moon_fade_seconds, 0.1))
	_settling = false


## 1 in open sky, 0 behind cloud, averaged around the disc.
func gap_at(profile: WorldAtmosphereProfile, moon: Vector3) -> float:
	if moon.y <= 0.0: return 0.0
	var right := Vector3.UP.cross(moon).normalized() * DISC_SPREAD
	var up := moon.cross(right)
	var total := 0.0
	for offset: Vector3 in [Vector3.ZERO, right, -right, up, -up]:
		total += 1.0 - cloud_at(profile, (moon + offset).normalized())
	return total / 5.0


## Cloud opacity, 0 to 1. moon_sky.gdshader repeats this formula.
func cloud_at(profile: WorldAtmosphereProfile, view: Vector3) -> float:
	var point := (Vector2(view.x, view.z) / (maxf(view.y, 0.0) + PLANE_LIFT) - drift) / CLOUD_TILE
	var edge := 1.0 - cover
	return smoothstep(edge - profile.moon_cloud_softness, edge + profile.moon_cloud_softness, _sample(point))


static func _sample(uv: Vector2) -> float:
	_build_field()
	var at := uv * CLOUD_SIZE - Vector2(0.5, 0.5)
	var cell := at.floor()
	var part := at - cell
	var x0 := posmod(int(cell.x), CLOUD_SIZE)
	var y0 := posmod(int(cell.y), CLOUD_SIZE) * CLOUD_SIZE
	var x1 := (x0 + 1) % CLOUD_SIZE
	var y1 := (y0 + CLOUD_SIZE) % (CLOUD_SIZE * CLOUD_SIZE)
	return lerpf(lerpf(_field[y0 + x0], _field[y0 + x1], part.x), lerpf(_field[y1 + x0], _field[y1 + x1], part.x), part.y)


static func cloud_texture() -> ImageTexture:
	_build_field()
	return _texture


## Values are ranks, spread evenly over 0 to 1, so a cover of 0.4 hides 40% of the sky.
static func _build_field() -> void:
	if _texture != null: return
	var noise := FastNoiseLite.new()
	noise.seed = _COVER_SALT
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.05
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(CLOUD_SIZE, CLOUD_SIZE)
	var order: Array[Vector2i] = []
	for index in range(CLOUD_SIZE * CLOUD_SIZE):
		order.append(Vector2i(image.get_pixel(index % CLOUD_SIZE, index / CLOUD_SIZE).r8, index))
	order.sort()
	_field.resize(order.size())
	for rank in range(order.size()): _field[order[rank].y] = float(rank) / (order.size() - 1)
	var ranked := Image.create_from_data(CLOUD_SIZE, CLOUD_SIZE, false, Image.FORMAT_RF, _field.to_byte_array())
	ranked.convert(Image.FORMAT_RH)
	_texture = ImageTexture.create_from_image(ranked)
