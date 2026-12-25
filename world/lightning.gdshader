shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;
// Light added to the haze: the sky and everything the haze already hides glow
// together, and nearer things stand dark in front. The sky shader cannot draw it,
// because the distance fog fully covers the sky.
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 tint : source_color = vec3(1.0);
uniform float glow_energy = 0.0;
uniform float bolt_energy = 0.0;
uniform float haze_begin = 24.0;
uniform float haze_end = 230.0;
uniform float haze_curve = 1.0;
uniform vec2 cloud_offset = vec2(0.0);
// Within the shortest camera range that shows the sky (the RV mirrors).
const float REACH = 30.0;

// Integer hash: a sine hash rounds differently between cells and shows seams.
float hash(vec2 p) {
	uvec2 cell = uvec2(ivec2(p) + 4096) * uvec2(1597334673u, 3812015801u);
	uint mixed = (cell.x ^ cell.y) * 1597334673u;
	return float((mixed ^ (mixed >> 16u)) & 65535u) / 65535.0;
}

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	// Vertices are directions, so the strike keeps its bearing in every camera.
	VERTEX = mat3(VIEW_MATRIX) * (VERTEX * REACH);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 surface = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float haze = pow(smoothstep(haze_begin, haze_end, length(surface.xyz / surface.w)), haze_curve);
	if (depth <= 0.0000001) haze = 1.0;
	float light;
	if (COLOR.r > 0.5) {
		float across = abs(UV.x);
		float core = 1.0 - smoothstep(0.10, 0.10 + max(fwidth(UV.x), 0.08), across);
		float halo = pow(max(1.0 - across, 0.0), 3.0) * 0.16;
		light = (core + halo) * COLOR.g * bolt_energy;
	} else {
		vec2 p = UV * vec2(4.2, 6.5) + cloud_offset;
		float cloud = noise(p) * 0.5 + noise(p * 2.1) * 0.28 + noise(p * 4.3) * 0.15 + noise(p * 8.9) * 0.07;
		// The clouds break up the edge, so the lit patch has no outline.
		float falloff = clamp(1.0 - length(UV) * mix(1.45, 1.0, cloud), 0.0, 1.0);
		falloff *= falloff * (3.0 - 2.0 * falloff);
		light = falloff * mix(0.25, 1.5, smoothstep(0.25, 0.75, cloud)) * glow_energy;
	}
	ALBEDO = tint * light;
	ALPHA = haze;
}
