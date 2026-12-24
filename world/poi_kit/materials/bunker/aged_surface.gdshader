shader_type spatial;
// Bunker walls, wainscots, ceilings and floors. Damage is drawn in world space from
// the room seed, so it runs unbroken across neighbouring panels and sealed doorways.

uniform sampler2D surface : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 coat : source_color = vec3(0.46, 0.48, 0.43);
uniform vec3 bare : source_color = vec3(0.36, 0.36, 0.33);
uniform vec3 rust : source_color = vec3(0.30, 0.17, 0.10);
uniform float grain = 0.5;
uniform float gloss : hint_range(0.0, 1.0) = 0.1;
uniform float peel : hint_range(0.0, 1.0) = 0.3;
uniform float damp : hint_range(0.0, 1.0) = 0.3;
uniform float streaks : hint_range(0.0, 1.0) = 0.3;
// Share of 2.4 m cells whose concrete has broken away.
uniform float spall : hint_range(0.0, 1.0) = 0.2;
// Tile edge in metres. Zero draws a plain coat.
uniform float tile = 0.0;
uniform float floor_y = 0.0;
uniform float room_height = 3.6;
uniform vec3 room_offset = vec3(0.0);
// How far standing water has slimed the walls above the floor. Zero is a dry room.
uniform float tide = 0.0;

varying vec3 world_position;
varying vec3 world_normal;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(cell), hash(cell + vec3(1, 0, 0)), f.x), mix(hash(cell + vec3(0, 1, 0)), hash(cell + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(cell + vec3(0, 0, 1)), hash(cell + vec3(1, 0, 1)), f.x), mix(hash(cell + vec3(0, 1, 1)), hash(cell + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

float fbm(vec3 p) {
	return value_noise(p) * 0.55 + value_noise(p * 2.13 + 7.1) * 0.29 + value_noise(p * 4.31 + 3.7) * 0.16;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 facing = abs(world_normal);
	bool level = facing.y > 0.7;
	vec2 plane = level ? world_position.xz : (facing.x > facing.z ? world_position.zy : world_position.xy);
	// Walls of each facing read their own slice of the noise.
	vec3 toward = round(world_normal);
	vec3 at = vec3(plane, dot(toward, vec3(5.0, 13.0, 29.0))) + room_offset;
	float above = world_position.y - floor_y;

	vec3 grit = texture(surface, plane * grain).rgb;
	float broad = fbm(at * 1.15);
	float fine = value_noise(at * 9.0);

	vec3 paint = coat * grit * mix(0.86, 1.10, broad);
	float shine = gloss;
	float relief = 0.0;
	float gone = 0.0;
	if (tile > 0.0) {
		vec2 grid = plane / tile;
		vec2 id = floor(grid);
		vec2 edge = min(fract(grid), 1.0 - fract(grid)) * tile;
		float width = max(fwidth(plane.x) + fwidth(plane.y), 0.001);
		float joint = 1.0 - smoothstep(0.003, 0.003 + width, min(edge.x, edge.y));
		float pick = hash(vec3(id, 3.0) + floor(room_offset));
		paint = coat * mix(0.88, 1.06, pick) * mix(vec3(1.0), grit, 0.35);
		paint = mix(paint, bare * 0.45, joint * 0.8);
		relief -= joint * 0.002;
		// Whole tiles fall together where the wall behind them is weak.
		gone = step(pick, smoothstep(0.80 - peel * 0.45, 0.95 - peel * 0.35, broad + 0.12) * 0.9);
	} else {
		float weak = broad + (fine - 0.5) * 0.16;
		float limit = mix(0.80, 0.47, peel);
		gone = smoothstep(limit - 0.012, limit + 0.012, weak);
		// A lifted, slightly paler lip surrounds each missing patch.
		float lip = smoothstep(limit - 0.05, limit - 0.012, weak) * (1.0 - gone);
		paint *= 1.0 + lip * 0.22;
		relief += lip * 0.0015;
	}
	vec3 raw = bare * texture(surface, plane * grain * 1.7 + 0.37).rgb * mix(0.8, 1.05, fine);
	vec3 color = mix(paint, raw, gone);
	shine *= 1.0 - gone;
	relief -= gone * 0.002;

	// Broken concrete: a ragged hollow of aggregate, with reinforcement in the large ones.
	if (spall > 0.0) {
		vec2 grid = at.xy / 2.4 + floor(at.z);
		vec2 id = floor(grid);
		float roll = hash(vec3(id, 11.0));
		if (roll < spall) {
			float size = mix(0.16, 0.46, hash(vec3(id, 23.0)));
			vec2 center = mix(vec2(0.28), vec2(0.72), vec2(hash(vec3(id, 5.0)), hash(vec3(id, 17.0))));
			vec2 from = (fract(grid) - center) * 2.4;
			float ragged = length(from * vec2(1.0, 0.8)) / size + (fbm(at * 5.0) - 0.5) * 1.5 + (value_noise(at * 21.0) - 0.5) * 0.22;
			float hollow = 1.0 - smoothstep(0.93, 1.0, ragged);
			float stones = value_noise(at * 34.0);
			vec3 inside = bare * grit * mix(0.42, 0.92, smoothstep(0.35, 0.75, stones));
			inside *= mix(1.0, 0.55, smoothstep(0.55, 0.95, ragged));
			relief = mix(relief, -0.02 * (1.0 - smoothstep(0.5, 1.0, ragged)) + stones * 0.004, hollow);
			if (size > 0.28) {
				float bar = min(abs(from.x + size * 0.22), abs(from.x - size * 0.34));
				float shown = (1.0 - smoothstep(0.009, 0.012, bar)) * (1.0 - smoothstep(0.55, 0.72, ragged));
				inside = mix(inside, rust * mix(0.7, 1.5, fine), shown);
				relief += shown * 0.012;
				// Rust weeps out of the hollow below the bars.
				float weep = (1.0 - smoothstep(0.0, 0.05, bar)) * step(from.y, 0.0) * (1.0 - smoothstep(size * 0.8, size * 2.4, -from.y));
				color = mix(color, rust * grit, level ? 0.0 : weep * 0.45);
			}
			color = mix(color, inside, hollow);
			shine *= 1.0 - hollow;
		}
	}

	float wet = 0.0;
	if (level) {
		float pool = smoothstep(0.60, 0.70, fbm(at * 0.62 + 19.0)) * damp;
		float grime = smoothstep(0.38, 0.75, fbm(at * 0.8 + 41.0));
		color *= mix(1.0, 0.62, grime);
		color *= mix(1.0, 0.55, pool);
		wet = world_normal.y > 0.0 ? pool : pool * 0.4;
	} else {
		// Water climbs from the slab and leaves a pale salt line at its limit.
		float reach = damp * (0.12 + 1.25 * fbm(vec3(at.x * 0.7, at.z, 2.0)));
		float line = reach + (fine - 0.5) * 0.10;
		wet = 1.0 - smoothstep(line - 0.16, line, above);
		float salt = smoothstep(line - 0.02, line + 0.01, above) * (1.0 - smoothstep(line + 0.01, line + 0.08, above)) * damp;
		color *= mix(1.0, 0.56, wet);
		color = mix(color, vec3(0.42, 0.42, 0.38) * grit, salt * 0.35);
		// Runs from the ceiling joint, some of them carrying rust.
		float fall = room_height - above;
		float column = value_noise(vec3(at.x * 4.6, above * 0.28, at.z));
		float run = smoothstep(0.86 - streaks * 0.30, 0.98 - streaks * 0.22, column);
		run *= 1.0 - smoothstep(0.25, 0.6 + 2.6 * value_noise(vec3(at.x * 2.1, at.z, 8.0)), fall);
		run *= mix(0.55, 1.0, value_noise(vec3(at.x * 26.0, above * 1.6, 4.0)));
		float iron = step(0.55, value_noise(vec3(at.x * 0.9, at.z, 31.0)));
		color = mix(color, mix(color * 0.42, rust * grit * 1.1, iron), run * 0.75);
		wet = max(wet, run * 0.5);
		if (tide > 0.0) {
			// Slime up from the water, hanging in strings, below the rings of older levels.
			float strings = value_noise(vec3(at.x * 11.0, above * 0.7, at.z + 60.0));
			float edge = tide * (0.62 + 0.45 * fbm(vec3(at.x * 1.3, at.z, 71.0)) + 0.35 * strings * strings);
			float slime = 1.0 - smoothstep(edge - 0.05, edge, above + (fine - 0.5) * 0.05);
			vec3 growth = mix(vec3(0.030, 0.036, 0.014), vec3(0.105, 0.110, 0.048), smoothstep(0.3, 0.75, fbm(at * 5.0 + 9.0)));
			float ring = 0.0;
			for (int i = 1; i <= 3; i++) {
				float level_y = tide * (1.0 + float(i) * 0.42) + (fbm(vec3(at.x * 0.9, at.z, float(i) * 7.0)) - 0.5) * 0.035;
				ring = max(ring, (1.0 - smoothstep(0.0, 0.035, abs(above - level_y))) * (0.9 - float(i) * 0.18) * smoothstep(0.25, 0.6, fine));
			}
			float stained = 1.0 - smoothstep(tide * 1.1, tide * 2.5, above);
			color *= mix(vec3(1.0), vec3(0.62, 0.58, 0.42), stained);
			color = mix(color, vec3(0.085, 0.066, 0.028), ring * 0.7);
			color = mix(color, growth, slime * 0.93);
			relief += slime * strings * 0.006;
			wet = max(wet, slime * mix(0.75, 1.0, strings));
		}
	}

	ALBEDO = color;
	ROUGHNESS = clamp(mix(0.95 - shine * 0.6, 0.28, wet * 0.75), 0.05, 1.0);
	SPECULAR = 0.4;
	// Bend the shading normal from the relief height.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	vec3 slope = sign(det) * (dFdx(relief) * r1 + dFdy(relief) * r2);
	// Screen derivatives spike along hard edges, so cap the tilt.
	slope *= min(1.0, 0.9 * abs(det) / max(length(slope), 1e-9));
	float near = 1.0 - smoothstep(6.0, 14.0, length(VERTEX));
	NORMAL = normalize(abs(det) * NORMAL - slope * near);
}
