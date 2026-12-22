shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
varying vec2 offset;

void vertex() {
	// Face the camera while preserving the jet's expansion from the nozzle.
	float size = length(MODELVIEW_MATRIX[0].xyz);
	MODELVIEW_MATRIX = mat4(vec4(size, 0., 0., 0.), vec4(0., size, 0., 0.),
		vec4(0., 0., size, 0.), MODELVIEW_MATRIX[3]);
	offset = fract(float(INSTANCE_ID) * vec2(0.37, 0.61));
}

void fragment() {
	vec2 p = UV + offset + vec2(0., TIME * 0.23);
	float eddies = texture(turbulence, p).r * 0.72 + texture(turbulence, p * 2.5).r * 0.28;
	float density = 1.0 - smoothstep(0.04, 0.5, length(UV - 0.5));
	ALBEDO = vec3(0.44, 0.51, 0.52);
	ALPHA = COLOR.a * density * smoothstep(0.25, 0.72, eddies) * 0.53;
}
