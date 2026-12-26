shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Skin grease and road dust left on the outside of a window. Rain erodes it in runs.

uniform sampler2D contact : filter_linear_mipmap, repeat_disable;
uniform float wash : hint_range(0.0, 1.0) = 0.0;
uniform float grain_offset = 0.0;
uniform float strength : hint_range(0.0, 1.0) = 0.85;
uniform vec3 grease : source_color = vec3(0.70, 0.71, 0.66);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 grain = UV + vec2(grain_offset, grain_offset * 0.61);
	float run = noise(vec2(grain.x * 24.0, 2.0 + grain.y * 1.5));
	float print = texture(contact, UV - vec2(0.0, wash * run * 0.22)).r;
	float patches = noise(grain * 9.0) * 0.6 + noise(grain * 31.0) * 0.4;
	float ridges = noise(grain * vec2(70.0, 95.0));
	float left = smoothstep(wash * 1.3 - 0.3, wash * 1.3, patches * 0.55 + run * 0.45);
	ALBEDO = grease;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	// Morning light comes through from the far side of the glass.
	BACKLIGHT = grease * 0.8;
	ALPHA = print * mix(0.45, 1.0, patches) * mix(0.7, 1.0, ridges) * left * strength * (1.0 - smoothstep(0.9, 1.0, wash));
}
