// Road surfaces drawn into the terrain: asphalt, gravel and dirt. Patterns use metres
// across and along the road, so paint, joints, cracks and treads follow every bend.
// Each one averages out as its pixel grows. Needs ground_ink.gdshaderinc first.
struct RoadSpot {
	vec2 at;      // metres from the centreline, metres along
	vec2 span;    // size of the pixel in those directions
	vec2 p;       // world XZ
	float pixel;  // longest side of the pixel on the ground
	float edge;   // signed distance past the edge of the surface
	float rim;    // size of the pixel across that edge
	float decay;  // paved: 0 sound to 1 broken. Dirt: depth of the hollows
	float apart;  // 0 where another road joins
	float sand;
	float wet;
	vec3 dust;    // colour of the soil beside the road
	float gloss;  // out: standing water or fresh tar
};

float road_near(float size, float pixel) { return 1.0 - smoothstep(0.22, 0.7, pixel / size); }

// Irregular cells: twice the distance to the border, then two hashes of the cell.
vec3 road_cells(vec2 p) {
	ivec2 home = ivec2(floor(p));
	float first = 9.0;
	float second = 9.0;
	ivec2 owner = home;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 id = home + ivec2(x, y);
			vec2 to = vec2(id) + 0.12 + 0.76 * ink_hash(id).xy - p;
			float d = dot(to, to);
			if (d < first) { second = first; first = d; owner = id; }
			else if (d < second) second = d;
		}
	}
	return vec3(sqrt(second) - sqrt(first), ink_hash(owner + ivec2(71, 113)).xy);
}

// A layer of round stones lit from one side. The share of cells that hold one is
// `share`. Returns brightness; `there` is the coverage and averages out from afar.
float road_stones(vec2 p, float per_metre, float pixel, float share, out float there) {
	float near = road_near(1.0 / per_metre, pixel);
	there = 0.52 * share;
	if (near <= 0.0 || share <= 0.0) return 0.96;
	p *= per_metre;
	ivec2 home = ivec2(floor(p));
	float best = 0.0;
	float shade = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 id = home + ivec2(x, y);
			vec3 roll = ink_hash(id + ivec2(19, 401));
			if (roll.z > share) continue;
			vec3 form = ink_hash(id + ivec2(877, 31));
			vec2 to = p - vec2(id) - 0.2 - 0.6 * roll.xy;
			vec2 axis = vec2(cos(form.x * 6.2832), sin(form.x * 6.2832));
			vec2 own = vec2(dot(to, axis), dot(to, vec2(-axis.y, axis.x)) * mix(1.1, 1.7, form.y)) / mix(0.24, 0.62, form.z * form.z);
			// Between round and square, so the outline is not a bubble.
			float reach = mix(length(own), max(abs(own.x), abs(own.y)) + 0.3 * min(abs(own.x), abs(own.y)), 0.55);
			float rim = 1.0 - smoothstep(0.86, 1.06, reach);
			if (rim > best) {
				best = rim;
				shade = (0.68 + 0.52 * fract(form.x * 7.0 + roll.z * 5.0)) * (1.0 + 0.34 * dot(to, vec2(0.62, -0.78)) / 0.45) * mix(1.0, 0.55, smoothstep(0.62, 1.0, reach));
			}
		}
	}
	there = mix(there, best, near);
	return mix(0.96, shade, near);
}

vec3 road_asphalt(inout RoadSpot s, out float cover) {
	float x = s.at.x;
	float y = s.at.y;
	float wide = max(s.span.x, s.span.y);
	float broad = ink_noise(s.at * vec2(0.27, 0.07) + 5.0);
	float blotch = ink_noise(s.p * 0.9 + 3.0);
	float streak = ink_noise(s.at * vec2(1.6, 0.16) + 21.0 + 0.7 * (blotch - 0.5));
	vec3 result = mix(vec3(0.064, 0.065, 0.066), vec3(0.142, 0.137, 0.124), clamp(0.18 + 0.55 * s.decay + 0.7 * (broad - 0.5) + 0.3 * (blotch - 0.5), 0.0, 1.0));
	result *= 0.88 + 0.24 * streak;
	float grit = ink_noise(s.p * 31.0);
	float fine = road_near(0.032, s.pixel);
	result *= 1.0 + 0.30 * (ink_noise(s.p * 6.0 + 15.0) - 0.5) * road_near(0.17, s.pixel);
	// Stone shows through where the binder has worn off.
	float chip;
	float stones = road_stones(s.p, 34.0, s.pixel, 0.5 + 0.45 * s.decay, chip);
	result = mix(result * (1.0 - 0.10 * fine), (result + 0.018) * (0.35 + stones), chip * (0.35 + 0.3 * s.decay));
	// Tyres polish two paths in each lane, and engines drip between them.
	float lane = abs(abs(x) - 2.1);
	float wheel = 1.0 - smoothstep(0.22, 0.62, abs(lane - 0.9));
	result *= 1.0 + 0.17 * wheel * (0.4 + streak);
	result *= 1.0 - 0.3 * (1.0 - smoothstep(0.1, 0.55, lane)) * smoothstep(0.3, 0.7, streak);

	// Repairs are square to the road and newer than what surrounds them.
	float young = 0.0;
	float crack = 0.0;
	float tar = 0.0;
	ivec2 bay = ivec2(int(floor(y / 13.0)), x > 0.0 ? 1 : 0);
	vec3 roll = ink_hash(bay + ivec2(37, 501));
	if (roll.x < 0.10 + 0.5 * smoothstep(0.2, 0.45, s.decay)) {
		vec3 form = ink_hash(bay + ivec2(913, 77));
		vec2 middle = vec2((x > 0.0 ? 1.0 : -1.0) * mix(1.1, 3.0, roll.y), (float(bay.x) + mix(0.35, 0.65, roll.z)) * 13.0);
		vec2 out_by = abs(s.at - middle) - vec2(mix(0.45, 1.25, form.x), mix(0.6, 3.6, form.y * form.y));
		float border = max(out_by.x, out_by.y) + 0.07 * (ink_noise(s.p * 3.1) - 0.5);
		young = 1.0 - smoothstep(-0.5 * wide - 0.01, 0.5 * wide + 0.01, border);
		result = mix(result, mix(vec3(0.047, 0.048, 0.051), vec3(0.098, 0.096, 0.092), form.z * form.z) * (0.8 + 0.4 * grit * fine + 0.2 * (1.0 - fine)), young * 0.9);
		tar = ink_cover(border, 0.022, wide) * 0.8;
	}

	// Cold joints across the road, then cracks along the seam and the wheel paths.
	float bar = floor(y / 11.0 + 0.5);
	vec3 joint = ink_hash(ivec2(int(bar), 219));
	float bend = ink_noise(vec2(x * 1.1, bar * 7.0)) - 0.5;
	float fret = ink_noise(s.at * 5.0 + 60.0) - 0.5;
	if (joint.x > 0.35) crack = ink_cover(y - bar * 11.0 - (joint.y - 0.5) * 4.0 - 0.30 * bend - 0.05 * fret, 0.008 + 0.022 * s.decay, s.span.y);
	for (int i = 0; i < 3; i++) {
		float from = i == 0 ? 0.24 : (i == 1 ? -3.35 : 3.1);
		float run = ink_noise(vec2(y * 0.09, float(i) * 31.0 + 4.0));
		float open = smoothstep(0.62 - 0.42 * s.decay, 0.74 - 0.42 * s.decay, run);
		float wander = 0.85 * (ink_noise(vec2(y * 0.35, float(i) * 17.0)) - 0.5) + 0.16 * (ink_noise(vec2(y * 2.3, float(i) * 9.0)) - 0.5);
		float line = x - from - wander - 0.05 * fret;
		float sealed = step(0.6, ink_hash(ivec2(int(floor(y / 23.0)), i + 400)).x);
		crack = max(crack, open * (1.0 - sealed) * ink_cover(line, 0.007 + 0.02 * s.decay * run, s.span.x));
		tar = max(tar, open * sealed * ink_cover(line, 0.034, s.span.x));
	}
	// Short cracks run in from either side.
	float rung = floor(y / 3.7 + 0.5);
	vec3 split = ink_hash(ivec2(int(rung), x > 0.0 ? 611 : 612));
	if (split.x < 0.2 + 0.6 * s.decay) {
		float line = y - rung * 3.7 - (split.y - 0.5) * 2.0 - 1.1 * (ink_noise(vec2(x * 0.7, rung * 3.0)) - 0.5) - 0.12 * fret;
		crack = max(crack, step(4.5 - abs(x), mix(0.8, 3.6, split.z)) * ink_cover(line, 0.006 + 0.014 * s.decay, s.span.y));
	}
	crack *= 1.0 - 0.85 * young;

	// Fatigue breaks the wheel paths and the edges into small blocks, and some are gone.
	float side = smoothstep(-1.5, 0.0, s.edge);
	float tired = smoothstep(0.60, 0.92, 0.66 * s.decay + 0.16 * wheel + 0.16 * side + 0.95 * (ink_noise(s.at * vec2(0.5, 0.24) + 90.0) - 0.42)) * (1.0 - young);
	float gone = 0.0;
	if (tired > 0.01) {
		vec2 warp = s.p * 6.2 + 1.1 * vec2(ink_noise(s.p * 2.6), ink_noise(s.p * 2.6 + 44.0)) + 0.16 * vec2(grit, ink_noise(s.p * 27.0 + 9.0));
		vec3 block = road_cells(warp);
		float near = road_near(0.16, s.pixel);
		crack = max(crack, smoothstep(0.0, 0.35, tired) * mix(0.2, ink_cover(block.x * 0.08, 0.0055, s.pixel), near));
		result *= mix(1.0, 0.84 + 0.32 * block.y, tired * near);
		gone = near * step(block.z, 0.55 * (tired - 0.45)) * smoothstep(0.03, 0.12, block.x);
	}
	if (gone > 0.0) {
		float rubble;
		float lit = road_stones(s.p + 3.1, 19.0, s.pixel, 0.85, rubble);
		result = mix(result, mix(s.dust * 0.50, vec3(0.20, 0.185, 0.155) * lit, rubble), gone * 0.92);
	}

	// Paint flakes off in chips, first under the tyres.
	float flake = 0.55 * ink_noise(s.p * 6.5 + 11.0) + 0.45 * ink_noise(s.at * vec2(2.2, 0.7) + 33.0);
	float chips = mix(0.5, ink_noise(s.p * 23.0), road_near(0.043, s.pixel));
	float hold = 0.22 + 0.34 * s.decay;
	float kept = smoothstep(hold - 0.05, hold + 0.07, flake + 0.22 * (chips - 0.5)) * (1.0 - young) * (1.0 - crack) * (1.0 - gone) * s.apart;
	float phase = mod(y, 10.0) - 5.0;
	float dash = mix(ink_cover(phase, 2.1, s.span.y), 0.42, smoothstep(3.0, 9.0, s.span.y));
	result = mix(result, vec3(0.50, 0.375, 0.155) * (0.85 + 0.3 * chips), 0.9 * kept * dash * ink_cover(x, 0.065, s.span.x));
	result = mix(result, vec3(0.50, 0.475, 0.40) * (0.85 + 0.3 * chips), 0.82 * kept * ink_cover(s.edge + 0.47, 0.055, s.rim));

	vec3 seam = mix(vec3(0.020, 0.020, 0.019), vec3(0.058, 0.066, 0.032), smoothstep(0.45, 0.9, s.decay) * smoothstep(0.45, 0.7, blotch) * (1.0 - s.sand));
	result = mix(result, mix(seam, s.dust * 0.5, 0.7 * s.sand), crack * 0.9);
	result = mix(result, vec3(0.026, 0.026, 0.028), tar * 0.85);
	s.gloss = max(s.gloss, 0.35 * tar);

	// Soil washes in from the verge in tongues, and wind leaves sand in sheets.
	float tongue = s.edge + 2.2 * (ink_noise(s.at * vec2(0.75, 0.33) + 70.0) - 0.56) + 0.5 * (ink_noise(s.p * 2.9) - 0.5);
	float drift = smoothstep(-0.9, 0.25, tongue) * (0.45 + 0.45 * max(s.decay, s.sand));
	drift = max(drift, s.sand * smoothstep(0.52, 0.74, ink_noise(s.p * vec2(0.17, 0.3) + 8.0) + 0.16 * (blotch - 0.5)) * 0.85);
	drift *= (1.0 - 0.45 * wheel) * mix(0.85, 0.60 + 0.5 * grit, fine);
	result = mix(result, s.dust * (0.84 + 0.3 * grit * fine), clamp(drift, 0.0, 0.92));
	// Dead leaves collect in the same places where there is no sand.
	float leaf_near = road_near(0.14, s.pixel);
	if (leaf_near > 0.0 && s.sand < 0.5) {
		vec3 leaf = road_cells(s.p * 7.0);
		float lies = step(1.0 - 0.55 * smoothstep(-1.6, 0.1, tongue) * (0.3 + s.wet), leaf.z) * smoothstep(0.30, 0.38, leaf.x);
		result = mix(result, mix(vec3(0.17, 0.105, 0.052), vec3(0.105, 0.085, 0.05), leaf.y), lies * leaf_near * (1.0 - 2.0 * s.sand) * 0.85);
	}

	// The edge breaks away in bites. A dark lip marks the thickness of the slab.
	float bite = s.decay * 0.75 * smoothstep(0.35, 0.8, ink_noise(vec2(y * 0.55, x > 0.0 ? 3.0 : 50.0)));
	float ragged = s.edge + bite + 0.20 * (ink_noise(s.p * 1.9 + 5.0) - 0.5) + 0.11 * (ink_noise(s.p * 7.0) - 0.5) + 0.05;
	float soft = 0.5 * s.rim + 0.012;
	cover = 1.0 - smoothstep(-soft, soft, ragged);
	result *= 1.0 - 0.55 * (1.0 - smoothstep(0.015, 0.07 + s.rim, -ragged));
	return result;
}

vec3 road_gravel(inout RoadSpot s, out float cover) {
	float side = abs(s.at.x);
	vec2 stir = vec2(ink_noise(s.p * 0.8 + 7.0), ink_noise(s.p * 0.8 + 88.0)) - 0.5;
	float blotch = 0.68 * ink_noise(s.p * 0.45 + 12.0 + stir) + 0.32 * ink_noise(s.p * 1.9 + 4.0);
	float drag = mix(ink_noise(s.at * vec2(1.9, 0.2) + 40.0 + stir), 0.5, smoothstep(0.3, 1.5, s.span.y));
	float track = (1.0 - smoothstep(0.3, 0.85, abs(side - 1.5 + 0.35 * (ink_noise(vec2(s.at.y * 0.12, 3.0)) - 0.5)))) * s.apart;
	track *= 0.65 + 0.5 * drag;
	// Loose stone is thrown onto the crown and out to both edges.
	float heap = max(1.0 - smoothstep(0.1, 0.75, side), smoothstep(2.1, 2.9, side));
	float loose = clamp(0.35 + 0.5 * heap + 0.55 * (blotch - 0.5) + 0.25 * s.decay - 0.75 * track, 0.0, 1.0);
	vec3 fines = mix(vec3(0.232, 0.212, 0.172), s.dust, 0.3) * (0.86 + 0.28 * drag);
	vec3 result = fines * (1.0 - 0.24 * track);
	float grit = ink_noise(s.p * 30.0);
	float fine = road_near(0.033, s.pixel);
	result *= 1.0 + fine * 0.5 * (grit - 0.5);
	result *= 1.0 + 0.34 * (ink_noise(s.p * 5.0 + 25.0) - 0.5) * road_near(0.2, s.pixel);
	// Three sizes of stone over packed fines.
	vec3 tint = mix(vec3(0.285, 0.280, 0.262), vec3(0.305, 0.266, 0.208), ink_noise(s.p * 2.2 + 3.0));
	float there;
	float lit = road_stones(s.p, 23.0, s.pixel, 0.25 + 0.7 * loose, there);
	result = mix(result * (1.0 - 0.2 * loose * fine), tint * 0.92 * lit, there * 0.85);
	lit = road_stones(s.p + 5.1, 12.0, s.pixel, 0.08 + 0.72 * loose, there);
	result = mix(result, tint * lit, there);
	lit = road_stones(s.p + 7.3, 5.5, s.pixel, 0.02 + 0.34 * loose * loose, there);
	result = mix(result, tint * 1.12 * lit, there);
	// Washboard across the wheel tracks where traffic braked.
	float board = smoothstep(0.52, 0.72, ink_noise(vec2(s.at.y * 0.035, 81.0)) + 0.2 * (s.decay - 0.4));
	float ripple = sin(s.at.y * 9.2 + 2.2 * ink_noise(s.at * vec2(0.8, 0.5))) * (1.0 - smoothstep(0.12, 0.34, s.span.y));
	result *= 1.0 + 0.16 * ripple * board * (1.0 - smoothstep(0.8, 1.7, abs(side - 1.5))) * s.apart;
	// Silt in the low spots, weeds on the crown once the traffic stops.
	result = mix(result, vec3(0.150, 0.126, 0.094) * (0.85 + 0.3 * grit * fine), smoothstep(0.54, 0.80, 0.7 * ink_noise(s.p * 0.42 + 31.0 + stir) + 0.3 * ink_noise(s.p * 2.3 + 17.0) + 0.16 * s.decay) * (0.35 + 0.4 * s.wet) * (1.0 - s.sand));
	float weeds = (1.0 - smoothstep(0.2, 0.75, side + 0.5 * (blotch - 0.5))) * smoothstep(0.45, 0.72, 0.62 * s.decay + 0.6 * (ink_noise(s.p * 1.1 + 64.0) - 0.15)) * s.apart * (1.0 - s.sand);
	result = mix(result, mix(vec3(0.125, 0.132, 0.066), vec3(0.20, 0.182, 0.10), ink_noise(s.p * 12.0)) * (0.7 + 0.6 * grit * fine), weeds * 0.8);
	result = mix(result, s.dust * (0.9 + 0.2 * grit * fine), s.sand * smoothstep(0.50, 0.72, blotch + 0.25 * smoothstep(1.5, 3.5, side)) * (1.0 - 0.6 * track) * 0.8);
	// The edge is a thinning scatter of stones, never a line.
	float thin = s.edge + 1.1 * (ink_noise(s.p * 0.8 + 90.0) - 0.5) + 0.35 * (ink_noise(s.p * 3.3) - 0.5);
	float share = 1.0 - smoothstep(-0.55, 1.25, thin);
	float stray = road_stones(s.p + 5.1, 12.0, s.pixel, 0.75 * share * share, there);
	float bed = 1.0 - smoothstep(-0.55, 0.15, thin);
	cover = max(bed, there);
	return mix(tint * stray, result, bed / max(cover, 0.001));
}

vec3 road_dirt(inout RoadSpot s, out float cover) {
	float side = abs(s.at.x);
	float blotch = ink_noise(s.p * 0.6 + 2.0);
	float drag = mix(ink_noise(s.at * vec2(3.2, 0.22) + 14.0), 0.5, smoothstep(0.3, 1.5, s.span.y));
	float grit = ink_noise(s.p * 32.0);
	float fine = road_near(0.031, s.pixel);
	float lane = side - 1.55 + 0.3 * (ink_noise(vec2(s.at.y * 0.16, s.at.x > 0.0 ? 6.0 : 23.0)) - 0.5);
	float track = (1.0 - smoothstep(0.22, 0.52, abs(lane))) * s.apart;
	vec3 earth = mix(mix(vec3(0.218, 0.164, 0.112), vec3(0.262, 0.212, 0.150), blotch), s.dust * 0.92, 0.25 + 0.35 * s.sand);
	earth *= (0.84 + 0.32 * drag) * (1.0 + 0.5 * fine * (grit - 0.5));
	// Wheels press the soil dark and leave a low ridge on either side.
	earth *= 1.0 - 0.34 * track;
	earth *= 1.0 + 0.20 * (smoothstep(0.34, 0.48, abs(lane)) - smoothstep(0.52, 0.80, abs(lane))) * s.apart;
	float damp = clamp(0.25 + 0.9 * s.wet + 0.6 * s.decay - 0.8 * s.sand, 0.0, 1.0);
	float tread_near = 1.0 - smoothstep(0.03, 0.10, max(s.span.x, s.span.y));
	if (tread_near > 0.0 && track > 0.0) {
		// Lugs in a chevron, kept where the ground was damp enough to take a print.
		float lug = sin((s.at.y + 0.55 * abs(lane)) * 31.0) * smoothstep(0.02, 0.07, abs(lane)) * (1.0 - smoothstep(0.25, 0.33, abs(lane)));
		float held = smoothstep(0.40, 0.66, ink_noise(s.at * vec2(0.9, 0.3) + 77.0) + 0.25 * (damp - 0.4));
		earth *= 1.0 + 0.26 * smoothstep(-0.25, 0.45, lug) * held * tread_near - 0.13 * held * tread_near;
	}
	earth *= 1.0 + 0.30 * (ink_noise(s.p * 5.0 + 41.0) - 0.5) * road_near(0.2, s.pixel);
	float there;
	float lit = road_stones(s.p, 13.0, s.pixel, 0.10 + 0.22 * blotch + 0.14 * smoothstep(1.9, 2.6, side), there);
	earth = mix(earth, vec3(0.262, 0.240, 0.200) * lit, there * 0.9);
	lit = road_stones(s.p + 4.7, 5.0, s.pixel, 0.03 + 0.05 * smoothstep(2.0, 2.7, side), there);
	earth = mix(earth, vec3(0.285, 0.272, 0.240) * lit, there);
	// Grass holds the crown and creeps in from the sides.
	float tuft = ink_noise(s.p * 1.3 + 51.0);
	float crown = (1.0 - smoothstep(0.15, 0.85, side + 0.9 * (tuft - 0.5))) * smoothstep(0.30, 0.55, ink_noise(vec2(s.at.y * 0.07, 19.0)) + 0.25 * (tuft - 0.5)) * s.apart;
	float blades = mix(0.5, ink_noise(vec2(dot(s.p, vec2(0.8, 0.6)) * 34.0, dot(s.p, vec2(-0.6, 0.8)) * 9.0)), road_near(0.05, s.pixel));
	vec3 grass = mix(vec3(0.098, 0.108, 0.050), vec3(0.235, 0.215, 0.122), blades);
	earth = mix(earth, grass, crown * mix(0.75, smoothstep(0.25, 0.5, blades + 0.35 * crown - 0.1), road_near(0.05, s.pixel)) * (1.0 - 0.85 * s.sand));
	// Rain stands in the hollows and dries back to a dark ring.
	float pool = s.decay + 0.34 * (blotch - 0.5) + 0.12 * (ink_noise(s.p * 3.7) - 0.5) + 0.22 * track - 0.5 * s.sand + 0.25 * (s.wet - 0.4);
	float ring = smoothstep(0.30, 0.58, pool);
	float water = smoothstep(0.62, 0.66 + 0.5 * s.pixel, pool);
	earth *= 1.0 - 0.42 * ring;
	earth = mix(earth, vec3(0.056, 0.050, 0.041), water * 0.88);
	s.gloss = max(s.gloss, max(0.3 * ring, water));
	float ragged = s.edge + 1.3 * (ink_noise(s.p * 0.7 + 33.0) - 0.5) + 0.7 * (ink_noise(s.p * 2.6 + 8.0) - 0.5) + 0.25 * (blades - 0.5);
	cover = 1.0 - smoothstep(-0.55, 0.12, ragged);
	return earth;
}
