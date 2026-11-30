shader_type fog;
uniform float density;
uniform float wetness;
uniform float border_start;
uniform vec2 height_fade;
uniform vec3 noise_scale;
uniform float noise_speed;
uniform vec2 wisp_threshold;
uniform vec2 torn_threshold_shift;
uniform vec2 wisp_density;
uniform vec2 wetness_density;
uniform vec3 mist_albedo;
// Wind offset in meters and how torn the mist is (0 to 1), set by WorldClock.
uniform vec3 drift = vec3(0.0);
uniform float torn = 0.0;
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
void fog() {
	vec3 edge = abs(UVW * 2.0 - 1.0);
	float border = 1.0 - smoothstep(border_start, 1.0, max(edge.x, edge.z));
	float height = 1.0 - smoothstep(height_fade.x, height_fade.y, UVW.y);
	float field = noise((WORLD_POSITION - drift) * noise_scale + vec3(0.0, TIME * noise_speed, 0.0));
	float wisps = smoothstep(wisp_threshold.x + torn_threshold_shift.x * torn, wisp_threshold.y + torn_threshold_shift.y * torn, field);
	DENSITY = density * border * height * mix(wisp_density.x, wisp_density.y, wisps) * mix(wetness_density.x, wetness_density.y, wetness);
	ALBEDO = mist_albedo;
}
