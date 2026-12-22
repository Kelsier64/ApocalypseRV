shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
// What a strike leaves on the ground around the crater: thrown soil, soot rays and split asphalt.
uniform float inner = 2.4; // Metres from the middle where the torn ring takes over.
uniform float outer = 7.5;
uniform float soot : hint_range(0, 1) = 1.0;
uniform float cracks : hint_range(0, 1) = 1.0;
uniform float pattern = 0.0;
uniform vec3 soil = vec3(0.15, 0.10, 0.063);
uniform sampler2D ground_texture : repeat_enable, filter_linear_mipmap;
varying vec2 spot;

void vertex() {
	spot = VERTEX.xz;
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.00004 * POSITION.w; // Reversed depth: a hair nearer than the terrain it follows.
}

float hash11(float n) {
	return fract(sin(n * 127.1 + pattern * 3.7) * 43758.5453);
}

float grain_at(vec2 p) {
	return dot(texture(ground_texture, p).rgb, vec3(0.333));
}

void fragment() {
	float away = length(spot);
	vec2 along = spot / max(away, 0.001);
	float grain = grain_at(spot * 0.45 + pattern);
	float ray = smoothstep(0.14, 0.40, textureLod(ground_texture, along * 0.42 + pattern * 0.37, 2.0).g);
	float span = outer - inner;
	float dark = soot * (1.0 - smoothstep(inner * 1.15, inner + span * (0.45 + 0.55 * ray), away + (grain - 0.25) * 2.4));
	float thrown = (1.0 - smoothstep(inner, outer * 0.92, away)) * smoothstep(0.20, 0.36, grain + 0.22 * (1.0 - (away - inner) / span) * ray);
	// Splits run outward, wandering a little and closing at their tips.
	float split = 0.0;
	for (int i = 0; i < 9; i++) {
		float n = float(i);
		float angle = (n + 0.7 * hash11(n)) / 9.0 * TAU;
		vec2 line = vec2(cos(angle), sin(angle));
		float tip = inner + span * (0.10 + 0.34 * hash11(n + 20.0));
		float bend = 0.07 * (abs(fract(away * (0.9 + hash11(n + 40.0)) + n * 0.37) * 4.0 - 2.0) - 1.0) + 0.03 * (abs(fract(away * 3.7 + n * 0.61) * 4.0 - 2.0) - 1.0);
		float gap = abs(line.x * spot.y - line.y * spot.x - bend * away * 0.25);
		float width = 0.06 * max(1.0 - away / tip, 0.0) + 0.002;
		float soft = max(fwidth(gap), 0.004);
		split = max(split, (1.0 - smoothstep(width, width + soft, gap)) * step(0.0, dot(line, spot)) * step(away, tip));
	}
	split *= cracks;
	vec3 color = mix(soil * mix(0.6, 1.3, smoothstep(0.1, 0.4, grain)), vec3(0.012, 0.011, 0.010), clamp(dark * 1.2, 0.0, 1.0));
	ALBEDO = mix(color, vec3(0.012), split);
	ALPHA = clamp(max(max(dark * 0.94, thrown * 0.7), split * 0.95), 0.0, 1.0) * (1.0 - smoothstep(outer * 0.9, outer, away));
	ROUGHNESS = 0.98;
	SPECULAR = 0.03;
}
