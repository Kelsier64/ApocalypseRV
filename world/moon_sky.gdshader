shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled, skip_vertex_transform;
// Moonlight added to the haze. As in lightning.gdshader, the sky and everything the
// haze already hides glow together, and nearer things stand dark in front.
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D cloud_field : repeat_enable, filter_linear;
uniform float cloud_tile = 6.0;
uniform float plane_lift = 0.2;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 moon_direction = vec3(0.0, 1.0, 0.0);
uniform float disc_energy = 0.0;
uniform float glow_energy = 0.0;
uniform float cover = 0.0;
uniform float softness = 0.1;
uniform vec2 drift = vec2(0.0);
uniform float haze_begin = 24.0;
uniform float haze_end = 230.0;
uniform float haze_curve = 1.0;
// The patch must stay inside the shortest camera range that shows the sky (the RV mirrors).
const float DISTANCE = 12.0;
const float DISC_RADIUS = 0.017;

varying vec3 view_direction;

vec3 srgb_to_linear(vec3 value) {
	return mix(value / 12.92, pow((value + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), value));
}

vec3 linear_to_srgb(vec3 value) {
	return mix(value * 12.92, 1.055 * pow(max(value, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), value));
}

void vertex() {
	view_direction = mat3(MODEL_MATRIX) * (VERTEX + vec3(0.0, 0.0, -1.0));
	VERTEX = mat3(VIEW_MATRIX) * (view_direction * DISTANCE);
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
	bool open_sky = depth <= 0.0000001;
	if (open_sky) haze = 1.0;

	vec3 eye = normalize(view_direction);
	// WorldMoon.cloud_at repeats this, so the ground darkens as the cloud arrives.
	vec2 plane = (eye.xz / (max(eye.y, 0.0) + plane_lift) - drift) / cloud_tile;
	float edge = 1.0 - cover;
	float cloud = smoothstep(edge - softness, edge + softness, texture(cloud_field, plane).r);
	float detail = texture(cloud_field, plane * 5.0 + 0.37).r * 0.6 + texture(cloud_field, plane * 13.0).r * 0.4;

	float angle = acos(clamp(dot(eye, moon_direction), -1.0, 1.0));
	float near = exp(-angle * 9.0);
	float wide = 1.0 - smoothstep(0.0, 0.95, angle);
	float lit = mix(1.0, mix(0.3, 1.25, detail), cloud);
	float light = (near * 0.8 + wide * wide * 0.22) * lit * glow_energy;
	// Grain breaks up the bands an 8-bit image shows in a gradient this dark.
	light *= 1.0 + 0.3 * (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) - 0.5);
	if (open_sky) {
		float disc = 1.0 - smoothstep(DISC_RADIUS * 0.9, DISC_RADIUS, angle);
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), moon_direction));
		vec2 face = vec2(dot(eye, side), dot(eye, cross(moon_direction, side))) / DISC_RADIUS;
		float seas = smoothstep(0.35, 0.75, texture(cloud_field, face * 0.09 + 0.21).r);
		light += disc * mix(1.0, 0.62, seas) * (1.0 - cloud) * disc_energy;
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Compatibility takes colors and ALBEDO as sRGB here.
	ALBEDO = linear_to_srgb(srgb_to_linear(tint) * light);
#else
	ALBEDO = tint * light;
#endif
	// The low sky stays as dark as the haze, so nothing far away gains an outline.
	ALPHA = haze * smoothstep(0.02, 0.30, eye.y);
}
