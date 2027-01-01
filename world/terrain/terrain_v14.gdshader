shader_type spatial;
render_mode cull_back;
#include "ground_ink.gdshaderinc"
#include "road_ground.gdshaderinc"
uniform sampler2D ground_texture : repeat_enable, filter_linear_mipmap;
uniform bool open_roads = false;
uniform bool sand_drift = false;
// Signed edge distance for asphalt, gravel and dirt, then centre paint offset.
varying vec4 road;
varying float lateral; // signed offset from the centreline of a loose road
varying float softness;
varying float decay; // of a paved road, or depth of a dirt road's hollows
varying float along; // metres along the road
varying vec4 minerals; // sand, gravel, peat, ash
varying vec3 world_position;
varying vec3 world_normal;
varying vec3 view_position;
void vertex() {
	road = CUSTOM0;
	lateral = CUSTOM1.r;
	softness = CUSTOM1.g;
	decay = CUSTOM1.b;
	along = CUSTOM1.a;
	minerals = sand_drift ? vec4(1.0, 0.0, 0.0, 0.0) : CUSTOM2;
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	view_position = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 p = world_position;
	vec3 weights = pow(abs(normalize(world_normal)), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	// The same world projections continue over cliff faces and distant sides.
	float xgrain = dot(textureLod(ground_texture, p.yz * 0.10, 3.0).rgb, vec3(0.333));
	float ygrain = dot(textureLod(ground_texture, p.xz * 0.10, 3.0).rgb, vec3(0.333));
	float zgrain = dot(textureLod(ground_texture, p.xy * 0.10, 3.0).rgb, vec3(0.333));
	float grain = dot(vec3(xgrain, ygrain, zgrain), weights);
	float stain = dot(textureLod(ground_texture, p.xz * 0.025, 4.0).rgb, vec3(0.333));
	float slope = 1.0 - abs(normalize(world_normal).y);
	float rock = max(smoothstep(0.18, 0.62, slope), UV2.x * smoothstep(0.16, 0.42, grain) * 0.72);
	float beds = 0.91 + 0.09 * sin(p.y * 0.83 + grain * 5.0);
	vec3 soil = COLOR.rgb * mix(0.74, 1.10, smoothstep(0.12, 0.40, grain)) * mix(0.87, 1.08, smoothstep(0.12, 0.40, stain));
	vec3 stone = mix(vec3(0.31, 0.32, 0.30), COLOR.rgb * 0.92, 0.58) * beds * mix(0.78, 1.08, smoothstep(0.12, 0.38, grain));
	// Wind ripples follow a single prevailing direction across tile borders.
	// Fade below pixel resolution before the crests start to shimmer.
	vec2 wind = vec2(dot(p.xz, vec2(0.83, 0.56)), dot(p.xz, vec2(-0.56, 0.83)));
	float phase = 19.0 * wind.x + 2.8 * sin(wind.y * 1.8 + wind.x * 0.5) + 6.0 * grain;
	phase += 1.8 * sin(3.4 * wind.y - wind.x + 8.0 * stain);
	float ripple = (sin(phase) + 0.35 * sin(phase * 2.0)) * (1.0 - smoothstep(0.6, 2.6, fwidth(phase)));
	float fleck = texture(ground_texture, p.xz * 0.77).r;
	float sand = sand_drift ? 1.0 : minerals.r * (1.0 - smoothstep(0.08, 0.3, slope));
	vec3 dune = mix(COLOR.rgb, vec3(0.72, 0.65, 0.49), 0.32 * smoothstep(0.16, 0.62, sand));
	dune *= 0.88 + 0.19 * grain + 0.21 * fleck + 0.088 * ripple * smoothstep(0.05, 0.32, grain);
	vec3 gravel_soil = mix(stone, vec3(0.32, 0.29, 0.25), 0.34) * (0.64 + fleck);
	vec3 peat = soil * vec3(0.68, 0.66, 0.55);
	vec3 ash = mix(soil, vec3(0.16, 0.15, 0.14), 0.72) * (0.80 + fleck);
	float loam = max(0.0, 1.0 - dot(minerals, vec4(1.0)));
	vec3 bed = soil * (loam + minerals.r - sand) + dune * sand
		+ gravel_soil * minerals.g + peat * minerals.b + ash * minerals.a;
	vec3 ground = sand_drift ? dune : mix(bed, stone, rock);
	float damp = UV2.y * (1.0 - smoothstep(0.10, 0.45, slope)) * smoothstep(0.15, 0.37, stain);
	ground *= 1.0 - damp * 0.25;
	ground = mix(ground, vec3(0.38, 0.35, 0.27) * mix(0.75, 1.0, grain), max(UV.x * 0.85, UV.y * 0.65));
	// Dirt tracks: COLOR.a is the distance to the centreline over 8 m. A ragged
	// band of packed mud with two darker wheel ruts either side of a grown-over crown.
	float track_distance = (open_roads ? 1.0 : COLOR.a) * 8.0 + (stain - 0.26) * 2.2;
	float mud = 1.0 - smoothstep(1.9, 2.8, track_distance);
	float rut = 1.0 - smoothstep(0.3, 0.7, abs(track_distance - 1.25));
	ground = mix(ground, vec3(0.2, 0.172, 0.135) * mix(0.8, 1.12, grain), mud * 0.88);
	ground *= 1.0 - rut * mud * 0.32;
	float paved = 0.0;
	float worn = mud;
	float loose = minerals.g;
	float gloss = 0.0;
	if (open_roads) {
		float near_edge = min(road.x, min(road.y, road.z));
		float broken = (grain - 0.22) * 1.4 + (stain - 0.23) * 1.5;
		float grit = clamp(0.66 + 0.98 * grain + 0.42 * stain, 0.68, 1.30);
		// On abandoned tracks the crown grows over before the wheel marks.
		float trace = smoothstep(0.0, 1.0, COLOR.a + (stain - 0.27) * 3.2 * COLOR.a * (1.0 - COLOR.a));
		// Trampled earth keeps the colour of the soil around it, in an uneven width.
		vec3 native = ground;
		float ragged = near_edge + broken + 2.2 * (ink_noise(p.xz * 0.31 + 50.0) - 0.5) + 0.9 * (ink_noise(p.xz * 1.3 + 12.0) - 0.5);
		float shoulder = trace * trace * (1.0 - smoothstep(-0.3, 2.6, ragged));
		ground = mix(ground, mix(native * 0.76, vec3(0.29, 0.246, 0.176), 0.3) * grit, shoulder);
		float wheel = 1.0 - smoothstep(0.22, 0.76, abs(abs(lateral) - 1.55 + broken * 0.19));
		float dirt = mix(trace * trace, sqrt(trace), wheel);
		RoadSpot spot;
		spot.at = vec2(lateral, along);
		spot.span = fwidth(spot.at);
		spot.p = p.xz;
		// Between the two sides: the long one alone erases detail a few metres ahead.
		vec2 sides = vec2(length(dFdx(p.xz)), length(dFdy(p.xz)));
		spot.pixel = pow(max(sides.x, sides.y), 0.6) * pow(max(min(sides.x, sides.y), 0.0001), 0.4);
		spot.decay = clamp(decay, 0.0, 1.0);
		spot.sand = clamp(sand, 0.0, 1.0);
		spot.wet = clamp(UV2.y, 0.0, 1.0);
		spot.dust = mix(mix(vec3(0.235, 0.204, 0.152), vec3(0.42, 0.365, 0.265), spot.sand), native * 0.78, 0.55) * grit;
		spot.gloss = 0.0;
		float cover = 0.0;
		if (road.z < 1.2) {
			spot.edge = road.z;
			spot.rim = fwidth(road.z);
			spot.apart = smoothstep(0.5, 3.5, min(road.x, road.y));
			vec3 earth = road_dirt(spot, cover);
			ground = mix(ground, earth, dirt * cover);
			spot.gloss *= dirt * cover;
		}
		// Broken edges on loose soil darken into continuous wet hollows.
		float soft = smoothstep(0.16, 0.88, softness - broken * 0.35);
		// Dry sand masks light staining while deep wheel-sinking mud stays visible.
		soft *= 1.0 - sand * (1.0 - smoothstep(0.48, 0.85, softness));
		vec3 clay = mix(vec3(0.185, 0.119, 0.073), vec3(0.071, 0.052, 0.039), soft);
		ground = mix(ground, clay * grit * (1.0 - wheel * dirt * 0.21), soft * 0.88);
		if (road.y < 2.2) {
			spot.edge = road.y;
			spot.rim = fwidth(road.y);
			spot.apart = smoothstep(0.5, 3.5, min(road.x, road.z));
			vec3 gravel = road_gravel(spot, cover);
			float gravelled = trace * cover;
			ground = mix(ground, gravel, gravelled);
			spot.gloss *= 1.0 - gravelled;
			loose = max(loose, 0.5 * gravelled);
		}
		if (road.x < 0.6) {
			spot.at.x = road.w;
			spot.span.x = fwidth(road.w);
			spot.edge = road.x;
			spot.rim = fwidth(road.x);
			spot.apart = smoothstep(0.5, 3.5, min(road.y, road.z));
			vec3 asphalt = road_asphalt(spot, cover);
			paved = trace * cover;
			ground = mix(ground, asphalt, paved);
		}
		gloss = spot.gloss;
		worn = max(worn, trace * (1.0 - smoothstep(-0.4, 0.45, near_edge + 0.55 * broken)));
	}
	if (ground_ink > 0.0) {
		InkPlane at = InkPlane(p.xz, dFdx(p.xz), dFdy(p.xz), 0.0);
		at.reach = max(length(at.dx), length(at.dy));
		float flat_share = 1.0 - smoothstep(0.25, 0.6, slope);
		// Marks gather in patches with bare ground between them.
		float patch_share = smoothstep(0.3, 0.62, ink_noise(p.xz * 0.21));
		float soft_soil = (loam + minerals.r - sand) + minerals.b;
		float open_soil = (1.0 - rock) * (1.0 - worn);
		float hard = max(rock, minerals.a * (1.0 - worn)) * (1.0 - paved);
		// Damp peat never cracks, and loam only where it has dried out.
		float dried = smoothstep(0.5, 0.68, ink_noise(p.xz * 0.13 + 30.0)) * (soft_soil - minerals.b) * open_soil;
		// Skip every kind of mark that this soil does not have.
		float cracked = max(hard * mix(0.4, 1.0, patch_share), dried * 0.8) * flat_share;
		float straw = soft_soil * open_soil * flat_share;
		float stony = (1.0 - worn) * (1.0 - 0.7 * sand) * flat_share;
		float rippled = sand * open_soil * flat_share * 0.7;
		float bedded = rock * (1.0 - flat_share);
		float marks = 0.0;
		if (cracked > 0.02) marks = ink_cracks(at, 0.95, 0.011) * cracked;
		if (straw > 0.02) marks = max(marks, ink_straw(at, 0.55, mix(0.12, 0.6, patch_share)) * straw);
		if (stony > 0.02) marks = max(marks, ink_pebbles(at, 0.62, mix(0.1, 0.32, patch_share) + 0.5 * loose) * stony);
		// One broken pen line along the lee of each wind ripple.
		float crest = ink_contours(phase + 0.5 * PI, 0.3);
		if (rippled > 0.02) marks = max(marks, crest * smoothstep(0.45, 0.7, ink_noise(p.xz * vec2(0.9, 1.3) + 9.0)) * rippled);
		float bed = ink_contours(p.y * 5.2 + grain * 9.0 + 2.0 * ink_noise(p.xz * 0.7), 0.22);
		if (bedded > 0.02) marks = max(marks, bed * smoothstep(0.42, 0.66, ink_noise(p.xz * 0.8 + p.y * 1.7)) * bedded);
		ground *= 1.0 - 0.72 * ground_ink * marks;
	}
	ALBEDO = ground;
	vec3 face = normalize(cross(dFdx(view_position), dFdy(view_position)));
	face *= dot(face, NORMAL) < 0.0 ? -1.0 : 1.0;
	// Keep readable facets without exaggerating every regular grid diagonal.
	NORMAL = normalize(mix(NORMAL, face, 0.38));
	ROUGHNESS = mix(0.98, 0.85, damp);
	SPECULAR = 0.04;
	if (open_roads) {
		float wet = smoothstep(0.58, 0.95, softness);
		ROUGHNESS = mix(ROUGHNESS, 0.48, wet);
		SPECULAR += wet * 0.18;
		ROUGHNESS = mix(ROUGHNESS, 0.12, gloss);
		SPECULAR = mix(SPECULAR, 0.5, gloss);
	}
}
