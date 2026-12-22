shader_type spatial;
// Lumps of soil and road thrown out by a strike. The grain comes from the terrain's own texture, so
// they match the ground they lie on.
uniform vec3 base = vec3(0.15, 0.10, 0.063);
uniform sampler2D ground_texture : repeat_enable, filter_linear_mipmap;
varying vec3 local;
varying vec3 facing;
varying float shade;

void vertex() {
	local = VERTEX;
	facing = NORMAL;
	shade = 0.78 + 0.44 * fract(float(INSTANCE_ID) * 0.618034);
}

void fragment() {
	vec3 weights = pow(abs(normalize(facing)), vec3(4.0));
	weights /= dot(weights, vec3(1.0));
	float grain = dot(texture(ground_texture, local.yz * 0.9).rgb * weights.x + texture(ground_texture, local.xz * 0.9).rgb * weights.y
		+ texture(ground_texture, local.xy * 0.9).rgb * weights.z, vec3(0.333));
	ALBEDO = base * shade * mix(0.5, 1.45, smoothstep(0.08, 0.42, grain));
	ROUGHNESS = 0.97;
	SPECULAR = 0.05;
}
