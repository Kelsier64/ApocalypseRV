// Pen marks on the ground for the Ink scene filter, which draws outlines but leaves
// flat faces empty. They are fixed to the world and take the soil's own shape: cracks,
// pebbles, straw, ripple crests and rock beds. Every line is averaged over its pixel and
// fades as it gets smaller, never at a distance, so nothing slides or shimmers.
global uniform float ground_ink; // 0 while the filter is off

struct InkPlane {
	vec2 p;
	vec2 dx;
	vec2 dy;
	float reach; // longest side of the pixel on the ground, in metres
};

vec3 ink_hash(ivec2 cell) {
	uvec2 v = uvec2(cell) * uvec2(1597334677u, 3812015801u);
	uint h = (v.x ^ v.y) * 1597334677u;
	h ^= h >> 15u;
	uvec3 r = uvec3(h, h * 2798796415u, h * 1979697957u);
	return vec3((r >> uvec3(8u)) & uvec3(0xffffu)) / 65535.0;
}

float ink_noise(vec2 p) {
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(ink_hash(i).x, ink_hash(i + ivec2(1, 0)).x, f.x), mix(ink_hash(i + ivec2(0, 1)).x, ink_hash(i + ivec2(1, 1)).x, f.x), f.y);
}

// Share of a pixel covered by a line, from the distance to its middle and its half width.
float ink_cover(float offset, float width, float pixel) {
	pixel = max(pixel, 0.0001);
	width = max(width, 0.3 * pixel);
	return clamp((min(offset + 0.5 * pixel, width) - max(offset - 0.5 * pixel, -width)) / pixel, 0.0, 1.0);
}

float ink_across(InkPlane at, vec2 normal) { return length(vec2(dot(normal, at.dx), dot(normal, at.dy))); }
float ink_near(InkPlane at, float size) { return 1.0 - smoothstep(0.12, 0.45, at.reach / size); }

// Broken edges of irregular plates. Some edges are missing so they never close into tiles.
float ink_cracks(InkPlane at, float size, float width) {
	float near = ink_near(at, size);
	if (near <= 0.0) return 0.0;
	vec2 p = at.p / size;
	// Uneven at two sizes, or the lines curl like hair.
	p += 0.2 * (vec2(ink_noise(p * 4.0), ink_noise(p * 4.0 + 57.0)) - 0.5) + 0.045 * (vec2(ink_noise(p * 11.0), ink_noise(p * 11.0 + 91.0)) - 0.5);
	ivec2 home = ivec2(floor(p));
	vec2 first = vec2(9.0), second = vec2(9.0);
	ivec2 first_id = home, second_id = home;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 id = home + ivec2(x, y);
			vec2 to = vec2(id) + ink_hash(id).xy - p;
			if (dot(to, to) < dot(first, first)) { second = first; second_id = first_id; first = to; first_id = id; }
			else if (dot(to, to) < dot(second, second)) { second = to; second_id = id; }
		}
	}
	vec2 normal = normalize(second - first + vec2(0.00001));
	float offset = dot(0.5 * (first + second), normal) * size;
	float kept = ink_hash(first_id + second_id + ivec2(911, 357)).x;
	float weight = mix(0.35, 1.0, ink_noise(at.p / size * 2.3 + 40.0));
	return near * step(0.42, kept) * ink_cover(offset, width * weight, ink_across(at, normal)) * smoothstep(0.35, 0.6, weight);
}

// Uneven rings, thin on the lit side and heavy below, like stones drawn with one turn of the pen.
float ink_pebbles(InkPlane at, float size, float share) {
	float near = ink_near(at, size * 0.6);
	if (near <= 0.0) return 0.0;
	ivec2 cell = ivec2(floor(at.p / size));
	vec3 roll = ink_hash(cell + ivec2(71, 13));
	vec3 form = ink_hash(cell + ivec2(17, 229));
	if (form.z > share) return 0.0;
	float radius = size * mix(0.05, 0.19, form.x * form.x);
	vec2 to = at.p - (vec2(cell) + mix(vec2(0.27), vec2(0.73), roll.xy)) * size;
	float turn = roll.z * 6.2832;
	to = vec2(cos(turn) * to.x + sin(turn) * to.y, (cos(turn) * to.y - sin(turn) * to.x) * mix(1.1, 1.7, form.y));
	float from = max(length(to), 0.0001);
	vec2 out_axis = to / from;
	vec2 facing = vec2(cos(turn) * out_axis.x - sin(turn) * out_axis.y, sin(turn) * out_axis.x + cos(turn) * out_axis.y);
	float side = dot(facing, vec2(0.6, 0.8));
	float angle = atan(out_axis.y, out_axis.x);
	radius *= 1.0 + 0.14 * sin(angle * 2.0 + form.x * 40.0) + 0.09 * sin(angle * 3.0 + form.y * 40.0);
	float weight = smoothstep(-0.9, 0.7, side);
	return near * mix(0.35, 1.0, weight) * ink_cover(from - radius, mix(0.003, 0.011, weight), ink_across(at, facing));
}

// Short strokes in small groups that lie nearly parallel, like hatching.
float ink_straw(InkPlane at, float size, float share) {
	float near = ink_near(at, size * 0.6);
	if (near <= 0.0) return 0.0;
	ivec2 cell = ivec2(floor(at.p / size));
	vec3 group = ink_hash(cell + ivec2(401, 53));
	if (group.z > share) return 0.0;
	float result = 0.0;
	for (int i = 0; i < 3; i++) {
		vec3 roll = ink_hash(cell * 3 + ivec2(i, 607 + i * 19));
		float turn = group.x * 6.2832 + (roll.x - 0.5) * 0.6;
		vec2 along = vec2(cos(turn), sin(turn));
		vec2 to = at.p - (vec2(cell) + mix(vec2(0.3), vec2(0.7), roll.yz)) * size;
		float reach = size * mix(0.1, 0.28, roll.y);
		float run = dot(to, along);
		vec2 normal = vec2(-along.y, along.x);
		float bend = dot(to, normal) + run * run * (roll.z - 0.5) * 2.0 / size;
		float taper = 1.0 - smoothstep(0.3, 1.0, abs(run) / reach);
		result = max(result, taper * ink_cover(bend, 0.009 * taper, ink_across(at, normal)));
	}
	return near * result;
}

// Lines where a running phase passes zero: ripple crests and rock beds.
float ink_contours(float phase, float width) {
	float pixel = fwidth(phase);
	return ink_cover(mod(phase + PI, TAU) - PI, width, pixel) * (1.0 - smoothstep(0.7, 2.2, pixel));
}
