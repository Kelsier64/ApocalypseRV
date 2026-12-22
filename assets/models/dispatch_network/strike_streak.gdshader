shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The blur of a falling round. The quad's Y runs from the tail (UV.y 0) to the nose and turns about it
// to face the eye.
void vertex() {
	vec3 along = normalize(MODEL_MATRIX[1].xyz);
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 side = normalize(cross(along, CAMERA_POSITION_WORLD - middle)) * length(MODEL_MATRIX[0].xyz);
	vec3 world = middle + side * VERTEX.x + MODEL_MATRIX[1].xyz * VERTEX.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float nose = UV.y;
	ALBEDO = mix(vec3(0.10, 0.095, 0.09), vec3(1.0, 0.42, 0.12), smoothstep(0.80, 0.97, nose) * smoothstep(0.35, 0.9, across));
	ALPHA = smoothstep(0.0, 0.7, across) * smoothstep(0.0, 0.6, nose) * 0.95;
}
