shader_type spatial;
render_mode cull_disabled, specular_disabled;

global uniform mat4 world_to_cabin;
// Stems part around the lens instead of slicing through the near plane.
uniform float part_radius = 0.95;
uniform float part_push = 0.55;
uniform float lens_clear = 0.4;
uniform float lens_full = 0.85;
uniform float sway = 0.05;
varying vec3 cabin;
varying float tint;
varying float lens;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = UV.y * UV.y;
	world.x += sin(TIME * 1.3 + root.x * 0.35 + root.z * 0.2) * sway * bend;
	world.z += cos(TIME * 1.1 + root.z * 0.31) * sway * 0.7 * bend;
	vec2 away = world.xz - CAMERA_POSITION_WORLD.xz;
	float reach = length(away);
	float beside = 1.0 - smoothstep(0.6, 1.6, abs(world.y - CAMERA_POSITION_WORLD.y));
	world.xz += away / max(reach, 0.01) * (1.0 - smoothstep(0.0, part_radius, reach)) * part_push * beside;
	tint = fract(sin(dot(root.xz, vec2(12.9898, 78.233))) * 43758.5453);
	lens = distance(world, CAMERA_POSITION_WORLD);
	cabin = (world_to_cabin * vec4(world, 1.0)).xyz;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	if (all(lessThan(abs(cabin), vec3(1.0)))) discard;
	// The last stems before the lens dissolve instead of filling the screen.
	if (lens < lens_clear + (lens_full - lens_clear) * fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy * 0.5), vec2(0.06711056, 0.00583715))))) discard;
	// Light the stand as one body: blades mostly share the ground's upward normal.
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	NORMAL = normalize(mix(NORMAL, up, 0.75));
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * mix(0.75, 1.2, tint);
	ROUGHNESS = 1.0;
}
