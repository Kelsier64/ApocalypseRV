shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;
// Ground overlay for the open-world playground: tile and region lines, and
// biome and forest-stand boundaries read from a per-tile map (R biome index,
// G blend band, B stand edge).
uniform vec2 spacing;
uniform bool show_tiles;
uniform bool show_biomes;
uniform bool show_stands;
uniform sampler2D map : filter_nearest, repeat_disable;
uniform vec2 origin;
uniform float size = 150.0;
varying vec2 point;

const vec3 PALETTE[8] = vec3[8](vec3(0.55, 0.85, 0.3), vec3(0.6, 0.6, 0.65), vec3(0.2, 0.7, 0.8),
	vec3(0.75, 0.55, 0.9), vec3(0.95, 0.4, 0.25), vec3(0.15, 0.6, 0.2), vec3(1.0, 0.86, 0.45), vec3(1.0));

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float aa = clamp(length(fwidth(point)) * 0.25, 0.08, 1.8);
	vec3 color = vec3(0.0);
	float alpha = 0.0;
	if (show_biomes || show_stands) {
		vec4 cell = texture(map, (point - origin) / size);
		if (show_biomes) {
			color = PALETTE[clamp(int(round(cell.r * 7.0)), 0, 7)];
			alpha = cell.g > 0.02 ? 0.55 : 0.16;
		}
		if (show_stands && cell.b > 0.5) {
			color = vec3(1.0);
			alpha = 0.75;
		}
	}
	if (show_tiles) {
		vec2 tile = abs(mod(point + spacing.x * 0.5, spacing.x) - spacing.x * 0.5);
		vec2 region = abs(mod(point, spacing.y) - spacing.y * 0.5);
		float line = min(tile.x, tile.y);
		float edge = min(region.x, region.y);
		float lines = (1.0 - smoothstep(0.14, 0.14 + aa, min(line, edge * 0.5))) * 0.88;
		if (lines > alpha) {
			color = edge < line + 0.5 ? vec3(1.0, 0.46, 0.06) : vec3(0.17, 0.89, 0.99);
			alpha = lines;
		}
	}
	ALBEDO = color;
	ALPHA = alpha;
}
