shader_type spatial;
render_mode cull_disabled, specular_disabled;

global uniform mat4 world_to_cabin;
uniform sampler2D surface_texture : source_color, filter_linear_mipmap;
uniform float cutout;
varying vec3 cabin;

void vertex() {
	cabin = (world_to_cabin * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (all(lessThan(abs(cabin), vec3(1.0)))) discard;
	vec4 leaf = texture(surface_texture, UV);
	ALBEDO = leaf.rgb * COLOR.rgb;
	ROUGHNESS = 1.0;
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = cutout;
}
