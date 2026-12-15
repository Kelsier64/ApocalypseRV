shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;
uniform vec2 spacing;
varying vec2 point;
void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	vec2 tile = abs(mod(point + spacing.x * 0.5, spacing.x) - spacing.x * 0.5);
	vec2 region = abs(mod(point, spacing.y) - spacing.y * 0.5);
	float line = min(tile.x, tile.y);
	float edge = min(region.x, region.y);
	float aa = clamp(length(fwidth(point)) * 0.25, 0.08, 1.8);
	ALBEDO = edge < line + 0.5 ? vec3(1.0, 0.46, 0.06) : vec3(0.17, 0.89, 0.99);
	ALPHA = (1.0 - smoothstep(0.14, 0.14 + aa, min(line, edge * 0.5))) * 0.88;
}
