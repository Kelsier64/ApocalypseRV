shader_type spatial;
// Fine dust wrapped in a box around the camera. It has no ambient or emission,
// so it shows only where a lamp or the flashlight reaches it.
render_mode world_vertex_coords, blend_add, depth_draw_never, cull_disabled, specular_disabled, ambient_light_disabled, fog_disabled;

uniform vec3 extent = vec3(9.0, 4.0, 9.0);
uniform float size = 0.0021;
uniform float strength = 0.075;

varying flat float weight;

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

void vertex() {
	float id = float(INSTANCE_ID) + 1.0;
	vec3 seat = vec3(hash(id * 12.9898), hash(id * 78.233), hash(id * 39.425)) * extent;
	vec3 phase = vec3(hash(id * 3.17), hash(id * 5.71), hash(id * 9.13)) * TAU;
	seat += vec3(sin(TIME * 0.11 + phase.x), sin(TIME * 0.07 + phase.y), cos(TIME * 0.09 + phase.z)) * 0.35;
	seat.y -= TIME * 0.012;
	vec3 at = CAMERA_POSITION_WORLD + mod(seat - CAMERA_POSITION_WORLD, extent) - extent * 0.5;
	float away = distance(at, CAMERA_POSITION_WORLD);
	// Hold distant grains near one pixel and dim them by the area they gain.
	float pixel = 2.0 * away / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float grain = size * mix(0.6, 1.6, hash(id * 7.77));
	float drawn = max(grain, pixel * 0.75);
	weight = min(1.0, (grain * grain) / (drawn * drawn) + 0.12);
	weight *= smoothstep(0.35, 0.9, away) * (1.0 - smoothstep(extent.x * 0.36, extent.x * 0.5, away));
	VERTEX = at + (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * drawn * 2.0;
	NORMAL = INV_VIEW_MATRIX[2].xyz;
}

void fragment() {
	float edge = 1.0 - smoothstep(0.2, 0.5, length(UV - 0.5));
	ALBEDO = vec3(1.0, 0.96, 0.88) * strength;
	ALPHA = edge * weight;
}

void light() {
	DIFFUSE_LIGHT += min(ATTENUATION * LIGHT_COLOR, vec3(6.0));
}
