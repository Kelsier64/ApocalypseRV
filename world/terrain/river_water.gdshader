shader_type spatial;
render_mode cull_disabled;
varying vec3 world_position;
void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	// UV2.x distinguishes open lake water from the narrow river current.
	// Break the crests into wind streaks and filter fine ripples at distance.
	vec2 p = world_position.xz;
	float footprint = max(length(dFdx(p)), length(dFdy(p)));
	float current = sin(world_position.x * 0.55 - TIME * 1.8 + sin(world_position.z * 0.8));
	float ripple = sin(world_position.x * 1.9 - world_position.z * 1.2 - TIME * 2.8);
	float depth = smoothstep(0.0, 0.24, min(UV.y, 1.0 - UV.y));
	vec3 deep_water = mix(vec3(0.055, 0.14, 0.14), vec3(0.16, 0.27, 0.24), current * 0.15 + ripple * 0.06 + 0.36);
	ALBEDO = mix(vec3(0.23, 0.27, 0.19), deep_water, depth);
	ROUGHNESS = 0.26;
	SPECULAR = 0.65;
	NORMAL_MAP = vec3(0.5 + ripple * 0.06, 0.5 + current * 0.08, 1.0);
	if (UV2.x > 0.5) {
		float breeze = sin(dot(p, vec2(0.103, 0.057)) + TIME * 0.41)
			+ sin(dot(p, vec2(-0.077, 0.16)) - TIME * 0.29);
		float swell = sin(dot(p, vec2(0.54, 0.32)) + breeze * 1.7 - TIME * 0.94);
		float chop = sin(dot(p, vec2(1.43, 1.19)) + 2.3 * swell - TIME * 1.8);
		float grain = sin(dot(p, vec2(6.31, 3.09)) - TIME * 3.7 + 2.6 * chop + breeze);
		grain *= 1.0 - smoothstep(0.06, 0.32, footprint);
		chop *= 1.0 - smoothstep(0.20, 0.80, footprint);
		float wave = (0.35 * swell + 0.5 * chop + 0.55 * grain) * (0.8 + 0.15 * breeze);
		vec3 lake = vec3(0.071, 0.151, 0.157) + vec3(0.014, 0.021, 0.019) * (wave + 0.32 * breeze);
		ALBEDO = mix(vec3(0.20, 0.235, 0.155), lake, smoothstep(0.0, 0.49, UV.y));
		ROUGHNESS = 0.36 + wave * 0.05;
		NORMAL_MAP = vec3(0.5 + 0.046 * wave, 0.5 + 0.028 * (grain - chop), 1.0);
	}
}
