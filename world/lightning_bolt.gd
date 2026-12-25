extends MeshInstance3D
class_name LightningBolt
## One strike drawn on the haze: a lit patch of cloud, with a forked channel when
## it is near enough to see. The mesh holds directions, not positions.
const SHADER := preload("res://world/lightning.gdshader")
## Strikes farther than this only light the cloud.
const VISIBLE_DISTANCE := 0.6
## Share of the visible strikes past CRAWL_FROM that run between clouds.
const CRAWL_CHANCE := 0.35
const CRAWL_FROM := 0.3
const FORK_BRIGHTNESS := 0.45

var _material := ShaderMaterial.new()
var _vertices := PackedVector3Array()
var _uvs := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func _init() -> void:
	_material.shader = SHADER
	# Behind the rain, which also draws without depth.
	_material.render_priority = -10
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The adaptation reference holds lit surfaces only, like the rain.
	layers = NightVisionEffect.LIGHT_LAYER
	custom_aabb = AABB(Vector3.ONE * -100000.0, Vector3.ONE * 200000.0)
	visible = false


static func direction(bearing: float, elevation: float) -> Vector3:
	return Vector3(sin(bearing) * cos(elevation), sin(elevation), cos(bearing) * cos(elevation))


static func is_visible_at(distance: float) -> bool:
	return distance <= VISIBLE_DISTANCE


## distance runs from 0 overhead to 1 at the edge of the storm.
func build(rng: RandomNumberGenerator, bearing: float, distance: float) -> void:
	_vertices.clear()
	_uvs.clear()
	_colors.clear()
	_indices.clear()
	var nearness := clampf(1.0 - distance / VISIBLE_DISTANCE, 0.0, 1.0)
	var top := lerpf(0.32, 0.95, nearness)
	_add_glow(bearing, top * 0.8, lerpf(0.85, 1.6, nearness))
	if is_visible_at(distance):
		var width := lerpf(0.010, 0.026, nearness)
		if distance > CRAWL_FROM and rng.randf() < CRAWL_CHANCE:
			var span := rng.randf_range(0.35, 0.6) * (1.0 if rng.randf() < 0.5 else -1.0)
			_add_channel(rng, bearing, Vector2(-span, top * rng.randf_range(0.8, 1.1)), Vector2(span, top * rng.randf_range(0.7, 1.0)), width, 1.0, rng.randi_range(3, 5))
		else:
			_add_channel(rng, bearing, Vector2(rng.randf_range(-0.2, 0.2), top), Vector2(0.0, -0.03), width, 1.0, rng.randi_range(3, 5) + roundi(nearness * 3.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var built := ArrayMesh.new()
	built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	built.surface_set_material(0, _material)
	mesh = built
	_material.set_shader_parameter("cloud_offset", Vector2(rng.randf_range(0.0, 100.0), rng.randf_range(0.0, 100.0)))


## Shares the haze range with the environment, so both hide the same things.
func light(glow: float, bolt: float, tint: Color, environment: Environment) -> void:
	visible = glow > 0.0
	if not visible: return
	_material.set_shader_parameter("tint", tint)
	_material.set_shader_parameter("glow_energy", glow)
	_material.set_shader_parameter("bolt_energy", bolt)
	_material.set_shader_parameter("haze_begin", environment.fog_depth_begin)
	_material.set_shader_parameter("haze_end", environment.fog_depth_end)
	_material.set_shader_parameter("haze_curve", environment.fog_depth_curve)


func _add_glow(bearing: float, elevation: float, reach: float) -> void:
	var center := direction(bearing, elevation)
	var right := Vector3.UP.cross(center).normalized()
	var up := center.cross(right)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		_vertices.append(center + right * corner.x * reach + up * corner.y * reach * 0.6)
		_uvs.append(corner)
		_colors.append(Color(0, 0, 0))
	_indices.append_array(PackedInt32Array([0, 1, 2, 0, 2, 3]))


## Points are radians off the bearing and above the horizon.
func _add_channel(rng: RandomNumberGenerator, bearing: float, from: Vector2, to: Vector2, width: float, brightness: float, forks: int) -> void:
	var points := _crooked(rng, from, to)
	_add_ribbon(bearing, points, width, brightness, to.y > 0.0)
	for fork in range(forks):
		var start := points[rng.randi_range(points.size() / 10, points.size() * 3 / 4)]
		var rest := to - start
		var turn := rng.randf_range(0.3, 0.9) * (1.0 if rng.randf() < 0.5 else -1.0)
		var tip := start + rest.rotated(turn) * rng.randf_range(0.3, 0.75)
		_add_channel(rng, bearing, start, tip, width * 0.6, brightness * FORK_BRIGHTNESS, forks / 4)


static func _crooked(rng: RandomNumberGenerator, from: Vector2, to: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array([from, to])
	var sway := from.distance_to(to) * 0.13
	for pass_index in range(6):
		var finer := PackedVector2Array()
		for i in range(points.size() - 1):
			var span := points[i + 1] - points[i]
			finer.append(points[i])
			finer.append(points[i] + span * 0.5 + span.orthogonal().normalized() * rng.randf_range(-sway, sway))
		finer.append(to)
		points = finer
		sway *= 0.55
	return points


## The main channel fades into the cloud where it starts, and at both ends when it
## runs between clouds. Forks thin out and dim toward their tips.
func _add_ribbon(bearing: float, points: PackedVector2Array, width: float, brightness: float, ends_in_cloud: bool) -> void:
	var main := brightness == 1.0
	var first := _vertices.size()
	for i in range(points.size()):
		var along := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side := along.orthogonal() * width
		var run := float(i) / (points.size() - 1)
		var left := 1.0 - run * (0.25 if main else 0.85)
		var cloud := smoothstep(0.0, 0.3, run) if main else 1.0
		if main and ends_in_cloud: cloud *= smoothstep(1.0, 0.7, run)
		for edge: float in [-1.0, 1.0]:
			var point := points[i] + side * edge * left
			_vertices.append(direction(bearing + point.x, point.y))
			_uvs.append(Vector2(edge, 0.0))
			_colors.append(Color(1.0, brightness * left * cloud, 0.0))
		if i == 0: continue
		var at := first + i * 2
		_indices.append_array(PackedInt32Array([at - 2, at - 1, at, at - 1, at + 1, at]))
