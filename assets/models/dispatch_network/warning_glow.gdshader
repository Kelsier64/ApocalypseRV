shader_type spatial;
// Halo of a roof warning lamp. It ignores fog, so the light shows through mist before the building does,
// and keeps a minimum size on screen, so a far lamp is never smaller than a dot.
render_mode unshaded, blend_mix, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never;

uniform vec3 ink : source_color = vec3(1.0, 0.05, 0.02);
uniform float level = 1.0; // 0 to 1, the lamp's brightness.
uniform float radius = 1.5; // Metres.
uniform float least = 0.0125; // Smallest radius over distance.

varying float close; // 1 near the lamp, 0 once the minimum size takes over.

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = max(radius, least * length(center));
	close = clamp(radius / (least * length(center)) - 0.4, 0.0, 1.0);
	// Toward the eye, clear of the lens and its cage, and of the whole lattice once it is only a dot.
	center -= normalize(center) * mix(5.0, 0.55, close);
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * 2.0 * size, 0.0), 1.0);
}

void fragment() {
	float away = length(UV - 0.5) * 2.0;
	float core = smoothstep(mix(0.62, 0.26, close), mix(0.30, 0.10, close), away);
	float halo = pow(max(1.0 - away, 0.0), 2.6) * 0.55;
	// Only a near lamp burns out to white; a far one has to stay red against a pale sky.
	ALBEDO = mix(ink, vec3(1.0, 0.42, 0.30), core * level * close) * mix(0.8, 1.5, level);
	// Dimming by color as well as by coverage keeps a dim lamp red instead of pink.
	ALPHA = clamp((core + halo) * sqrt(level), 0.0, 1.0);
}
