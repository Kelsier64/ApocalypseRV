shader_type spatial;
render_mode cull_back;
uniform sampler2D ground_texture : repeat_enable, filter_linear_mipmap;
uniform bool open_roads = false;
// Signed edge distance for asphalt, gravel and dirt, then centre paint offset.
varying vec4 road;
varying float lateral;
varying float softness;
varying vec3 world_position;
varying vec3 world_normal;
varying vec3 view_position;
void vertex() {
	road = CUSTOM0;
	lateral = CUSTOM1.r;
	softness = CUSTOM1.g;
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
	vec3 ground = mix(soil, stone, rock);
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
	if (open_roads) {
		float near_edge = min(road.x, min(road.y, road.z));
		float broken = (grain - 0.22) * 1.4 + (stain - 0.23) * 1.5;
		float grit = clamp(0.66 + 0.98 * grain + 0.42 * stain, 0.68, 1.30);
		// On abandoned tracks the crown grows over before the wheel marks.
		float trace = smoothstep(0.0, 1.0, COLOR.a + (stain - 0.27) * 3.2 * COLOR.a * (1.0 - COLOR.a));
		float shoulder = trace * trace * (1.0 - smoothstep(0.1, 2.5, near_edge + broken));
		ground = mix(ground, vec3(0.29, 0.246, 0.176) * grit, shoulder);
		float wheel = 1.0 - smoothstep(0.22, 0.76, abs(abs(lateral) - 1.55 + broken * 0.19));
		vec3 earth = vec3(0.215, 0.155, 0.103) * grit * (1.0 - wheel * 0.31);
		float dirt = mix(trace * trace, sqrt(trace), wheel);
		ground = mix(ground, earth, dirt * (1.0 - smoothstep(-0.8, 0.65, road.z + broken)));
		// Broken edges on loose soil darken into continuous wet hollows.
		float soft = smoothstep(0.16, 0.88, softness - broken * 0.35);
		vec3 clay = mix(vec3(0.185, 0.119, 0.073), vec3(0.071, 0.052, 0.039), soft);
		ground = mix(ground, clay * grit * (1.0 - wheel * dirt * 0.21), soft * 0.88);
		vec3 gravel = vec3(0.265, 0.251, 0.213) * grit;
		ground = mix(ground, gravel, 1.0 - smoothstep(-0.4, 0.45, road.y + 0.55 * broken));
		vec3 asphalt = vec3(0.084, 0.083, 0.078) * grit;
		float aa = max(fwidth(road.w), 0.02);
		float stripe = 1.0 - smoothstep(0.065 - aa * 0.5, 0.065 + aa * 0.5, abs(road.w));
		float line = 1.0 - smoothstep(0.025, 0.12 + aa * 0.38, abs(road.x + 0.44));
		float paint = smoothstep(0.09, 0.34, grain) * smoothstep(0.2, 2.3, min(road.y, road.z));
		asphalt = mix(asphalt, vec3(0.70, 0.53, 0.23), stripe * paint * (1.0 - smoothstep(-2.6, -1.0, road.x)));
		asphalt = mix(asphalt, vec3(0.68, 0.63, 0.48), line * 0.66 * paint);
		ground = mix(ground, asphalt, 1.0 - smoothstep(-0.18, 0.16, road.x + 0.19 * broken));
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
	}
}
