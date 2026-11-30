shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, specular_disabled;

uniform vec3 camera_center;
uniform float simulation_time = 0.0;
uniform float radius;
uniform float field_height;
uniform bool distant = false;
uniform float density = 1.0;
// Horizontal wind in m/s; drops drift downwind as they fall.
uniform vec3 wind = vec3(0.0);
uniform sampler2D near_cover : filter_nearest, repeat_disable;
uniform sampler2D far_cover : filter_nearest, repeat_disable;
uniform vec2 fall_speed;
uniform vec2 streak_width;
uniform vec2 streak_size;
uniform float distant_width;
uniform vec2 near_fade;
uniform vec2 far_fade;
uniform float radius_fade_start;
uniform vec2 height_fade;
uniform vec2 opacity_range;
uniform float taper_power;
uniform vec2 line_width;
uniform float line_min_aa;
uniform vec3 drop_albedo;
uniform float drop_roughness;
uniform float drop_backlight;
uniform float near_cell;
uniform float far_cell;
uniform float near_extent;
varying float visibility;
varying float opacity;

#include "res://world/weather_shelter.gdshaderinc"

void vertex() {
	vec3 seed = MODEL_MATRIX[3].xyz;
	float speed = mix(fall_speed.x, fall_speed.y, INSTANCE_CUSTOM.b);
	vec3 point;
	point.y = camera_center.y + field_height * 0.5 - mod(camera_center.y + field_height * 0.5 - seed.y + simulation_time * speed, field_height);
	// Horizontal travel per metre fallen. Offsetting by height relative to the
	// camera keeps the lean bounded and moves each drop downwind as it falls.
	vec2 lean = wind.xz / speed;
	point.xz = mod(seed.xz - lean * (point.y - camera_center.y) - camera_center.xz + vec2(radius), vec2(radius * 2.0)) - vec2(radius) + camera_center.xz;
	float distance_to_camera = length(point.xz - camera_center.xz);
	float width = mix(streak_width.x, streak_width.y, INSTANCE_CUSTOM.r);
	float streak_length = mix(streak_size.x, streak_size.y, INSTANCE_CUSTOM.g);
	if (distant) width *= distant_width;
	float height_limit;
	if (all(lessThan(abs(point.xz - camera_center.xz), vec2(near_extent)))) {
		height_limit = surface_height(near_cover, point.xz, near_cell);
		float half_cell = near_cell * 0.5;
		// Conservative edge samples avoid streaks leaking along static roof edges.
		height_limit = max(height_limit, surface_height(near_cover, point.xz + vec2(half_cell, half_cell), near_cell));
		height_limit = max(height_limit, surface_height(near_cover, point.xz + vec2(-half_cell, half_cell), near_cell));
		height_limit = max(height_limit, surface_height(near_cover, point.xz + vec2(half_cell, -half_cell), near_cell));
		height_limit = max(height_limit, surface_height(near_cover, point.xz + vec2(-half_cell, -half_cell), near_cell));
	} else {
		height_limit = surface_height(far_cover, point.xz, far_cell);
	}
	visibility = smoothstep(near_fade.x, near_fade.y, distance_to_camera) * (1.0 - smoothstep(radius * radius_fade_start, radius, distance_to_camera));
	if (distant) visibility *= smoothstep(far_fade.x, far_fade.y, distance_to_camera);
	visibility *= 1.0 - smoothstep(field_height * height_fade.x, field_height * height_fade.y, abs(point.y - camera_center.y));
	visibility *= smoothstep(height_limit + streak_length * 0.5, height_limit + streak_length, point.y);
	if (under_roof(point - vec3(0.0, streak_length * 0.5, 0.0))) visibility = 0.0;
	opacity = mix(opacity_range.x, opacity_range.y, INSTANCE_CUSTOM.a) * density;
	vec3 right = vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z);
	right = length(right) > 0.001 ? normalize(right) : vec3(1.0, 0.0, 0.0);
	// Streaks lie along the drop's path, upwind at the top.
	vec3 path = vec3(-lean.x, 1.0, -lean.y);
	vec3 offset = right * VERTEX.x * width + path * VERTEX.y * streak_length;
	VERTEX = (VIEW_MATRIX * vec4(point + offset, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	if (visibility < 0.001) VERTEX = vec3(0.0, 0.0, -0.01);
}

void fragment() {
	float taper = pow(max(sin(UV.y * 3.14159265), 0.0), taper_power);
	float aa = max(fwidth(UV.x), line_min_aa);
	float line = 1.0 - smoothstep(line_width.x * taper - aa, line_width.y * taper + aa, abs(UV.x - 0.5));
	ALBEDO = drop_albedo;
	ROUGHNESS = drop_roughness;
	BACKLIGHT = vec3(drop_backlight);
	ALPHA = line * taper * opacity * visibility;
}
