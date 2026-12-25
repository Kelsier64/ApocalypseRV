shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Building kit finish. The photo texture supplies value detail; the finish tint
// supplies the colour, so every building stays inside the GDD's cold, low
// saturation palette. keep_color lets rust and stains show their own hue.
// UV is building-local metres (written by BuildingKit); UV2.x is local height,
// COLOR.r a per-piece shade and COLOR.a marks chamfered edges.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(0.55, 0.56, 0.54, 1.0);
uniform vec4 mean_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float keep_color : hint_range(0.0, 1.0) = 0.0;
uniform float detail : hint_range(0.0, 2.0) = 1.0;
uniform float texel_meters = 2.0;
uniform float roughness_scale = 1.0;
uniform float normal_strength = 1.0;
uniform float grime_height = 1.1;
uniform float grime : hint_range(0.0, 1.0) = 0.35;
uniform float edge_wear : hint_range(0.0, 1.0) = 0.3;
// Decades outdoors: cloudy cement, runoff streaks, board marks and moss. Zero leaves
// the finish as photographed.
uniform float weather : hint_range(0.0, 1.0) = 0.0;

varying float v_height;
varying float v_shade;
varying float v_edge;
varying float v_up;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}

// Rotated octaves, so patches never show the noise lattice.
float patches(vec2 p) {
	const mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float sum = 0.5 * value_noise(p);
	p = turn * p * 2.1 + 7.3;
	sum += 0.3 * value_noise(p);
	p = turn * p * 2.3 + 3.1;
	return sum + 0.2 * value_noise(p);
}

void vertex() {
	v_height = UV2.x;
	v_shade = COLOR.r;
	v_edge = COLOR.a;
	v_up = NORMAL.y;
}

void fragment() {
	vec2 uv = UV / texel_meters;
	vec3 photo = texture(albedo_tex, uv).rgb;
	float mean_luma = max(dot(mean_color.rgb, LUMA), 0.02);
	float ratio = dot(photo, LUMA) / mean_luma;
	vec3 value = tint.rgb * mix(1.0, ratio, detail);
	vec3 hue = photo * (dot(tint.rgb, LUMA) / mean_luma);
	vec3 colour = mix(value, hue, keep_color);
	// Rising damp and splash grime near the building's base.
	float damp = 1.0 - smoothstep(0.0, grime_height, v_height);
	colour *= 1.0 - grime * damp * clamp(1.15 - ratio * 0.5, 0.3, 1.0);
	// Chamfered edges read as handled, chipped wear.
	colour = mix(colour, colour * 1.3 + vec3(0.015), edge_wear * v_edge);
	if (weather > 0.0) {
		float wall = 1.0 - smoothstep(0.3, 0.7, abs(v_up));
		float cloud = patches(UV * 0.55);
		vec3 aged = colour * (0.62 + 0.72 * cloud);
		// Runoff: narrow in u, long in v, gathered under a few wet stretches.
		float drift = UV.y + 2.4 * value_noise(vec2(UV.x * 6.0, 1.0));
		float run = value_noise(vec2(UV.x * 5.5, drift * 0.22)) * 0.65 + value_noise(vec2(UV.x * 14.0, drift * 0.5)) * 0.35;
		run = smoothstep(0.5, 0.78, run) * smoothstep(0.25, 0.7, value_noise(vec2(UV.x * 0.7, 3.0)));
		aged *= 1.0 - 0.5 * run * wall;
		// Shuttering boards, faded out before the lines shimmer.
		float board = abs(fract(UV.y / 0.42) - 0.5) * 0.42;
		float width = fwidth(UV.y);
		aged *= 1.0 - 0.2 * wall * smoothstep(0.194 - width, 0.206, board) * (1.0 - smoothstep(0.02, 0.07, width));
		float moss = smoothstep(0.52, 0.8, patches(UV * 1.3 + 31.0) + 0.22 * smoothstep(0.5, 0.9, v_up) + 0.2 * (1.0 - smoothstep(0.0, 0.7, v_height)));
		aged = mix(aged, vec3(0.085, 0.1, 0.052) * (0.7 + 0.6 * ratio), 0.75 * moss);
		colour = mix(colour, aged, weather);
	}
	ALBEDO = clamp(colour * v_shade, vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(texture(rough_tex, uv).r * roughness_scale, 0.04, 1.0);
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
