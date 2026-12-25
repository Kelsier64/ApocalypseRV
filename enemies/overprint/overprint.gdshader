shader_type spatial;
render_mode cull_disabled;
// Printed stock. UV2 holds the print's age and the height it was laid down at.
// Bodies and masks read COLOR as grime, wet and melted shares; the core reads it as the square root of its colour.

uniform int surface_kind : hint_range(0, 2) = 0; // 0 body, 1 mask, 2 core
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 mask_color : source_color = vec3(0.66, 0.64, 0.58);
uniform vec3 dirt_color : source_color = vec3(0.17, 0.15, 0.12);
uniform vec3 stock_color : source_color = vec3(0.37, 0.335, 0.29);
uniform vec3 raw_color : source_color = vec3(0.21, 0.10, 0.085);
uniform float layer_height = 0.011;
uniform float layer_depth : hint_range(0.0, 0.01) = 0.0016;

// The line the body lies along, see overprint_spine.gd. Ground point and headroom, then
// the direction to the right on the ground with the room to the left and right.
const int STATIONS = 32;
const float SPACING = 0.5;
const float FRONT = -3.0;
uniform bool bent = false;
uniform int stations = 13; // The ones in use.
// How far behind the actor's model origin this segment lies.
instance uniform float along = 0.0;
// How far a newly fused body has pushed out of the core.
instance uniform float risen : hint_range(0.0, 1.0) = 1.0;
uniform mat4 to_body = mat4(1.0);
uniform vec4 spine[STATIONS];
uniform vec4 flank[STATIONS];

// Flesh keeps its shape until it nears the wall, then piles up against it.
float press(float value, float limit) {
	float loose = limit * 0.55;
	return value < loose ? value : loose + (limit - loose) * tanh((value - loose) / (limit - loose));
}

void vertex() {
	if (bent) {
		vec3 body = (to_body * vec4(VERTEX, 1.0)).xyz;
		vec3 facing = mat3(to_body) * NORMAL;
		body = mix(vec3(body.x * 0.2, 1.1 + (body.y - 1.1) * 0.2, body.z * 0.2), body, risen);
		body.z += along;
		float place = (body.z - FRONT) / SPACING;
		float held = clamp(place, 0.0, float(stations) - 1.001);
		int i = int(held);
		vec4 line = mix(spine[i], spine[i + 1], fract(held));
		vec4 side = mix(flank[i], flank[i + 1], fract(held));
		side.xy = normalize(side.xy);
		vec3 right = vec3(side.x, 0.0, side.y);
		vec3 back = vec3(-side.y, 0.0, side.x);
		float x = body.x < 0.0 ? -press(-body.x, side.z) : press(body.x, side.w);
		vec3 world = line.xyz + right * x + vec3(0.0, press(body.y, line.w), 0.0) + back * (place - held) * SPACING;
		mat3 to_local = transpose(mat3(MODEL_MATRIX));
		VERTEX = to_local * (world - MODEL_MATRIX[3].xyz);
		NORMAL = to_local * (right * facing.x + vec3(0.0, facing.y, 0.0) + back * facing.z);
	}
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float smudge(vec2 p) {
	float total = 0.0;
	float weight = 0.55;
	for (int i = 0; i < 4; i++) {
		vec2 cell = floor(p);
		vec2 f = smoothstep(0.0, 1.0, fract(p));
		total += weight * mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x), mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x), f.y);
		p = p * 2.3 + 7.1;
		weight *= 0.5;
	}
	return total;
}

void fragment() {
	float wet = COLOR.g;
	vec3 base;
	if (surface_kind == 2) {
		base = COLOR.rgb * COLOR.rgb;
		wet = 0.55;
	} else {
		float age = UV2.x;
		base = surface_kind == 1 ? mask_color : texture(atlas, UV).rgb;
		// Years on the bed bleach the cloth towards a brown grey.
		float grey = dot(base, vec3(0.30, 0.59, 0.11));
		base = mix(base, vec3(1.06, 1.0, 0.86) * grey, age * (surface_kind == 1 ? 0.2 : 0.55));
		base *= mix(1.0, surface_kind == 1 ? 0.88 : 0.72, age);
		// The seed of the pattern is the print's age, so no two masks are stained alike.
		float spots = smudge(vec2(UV2.y * (surface_kind == 1 ? 26.0 : 9.0), dot(UV, vec2(31.0, 17.0))) + age * 53.0);
		float grime = COLOR.r + (spots - 0.5) * (surface_kind == 1 ? 2.2 : 1.1) * age;
		base = mix(base, dirt_color, clamp(grime, 0.0, 1.0) * 0.80);
		base = mix(base, stock_color * 0.7, smoothstep(0.35, 0.80, COLOR.b) * 0.8);
		base = mix(base, raw_color, smoothstep(0.30, 0.80, wet) * 0.75);
	}
	float layers = UV2.y / layer_height;
	float ridge = 0.5 + 0.5 * sin(layers * TAU);
	float near = 1.0 - smoothstep(0.25, 0.7, fwidth(layers)); // Lines finer than a pixel fade out.
	ALBEDO = base * mix(1.0, 0.84 + 0.22 * ridge, near);
	vec3 across = dFdx(VERTEX);
	vec3 down = dFdy(VERTEX);
	vec3 r1 = cross(down, NORMAL);
	vec3 r2 = cross(NORMAL, across);
	float area = dot(across, r1);
	float bump = ridge * layer_depth * near;
	NORMAL = normalize(abs(area) * NORMAL - sign(area) * (dFdx(bump) * r1 + dFdy(bump) * r2));
	ROUGHNESS = mix(0.88, 0.38, clamp(wet, 0.0, 1.0));
	SPECULAR = 0.4;
}
