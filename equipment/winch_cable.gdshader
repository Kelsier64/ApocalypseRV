shader_type spatial;
// Wire rope on a unit cylinder that the winch stretches along Y. Strands keep
// their real pitch at any length and travel with the hook end.
uniform vec3 steel : source_color = vec3(0.4, 0.4, 0.38);
uniform float pitch = 230.0;
varying float along;

void vertex() {
	along = (VERTEX.y - 0.5) * length(MODEL_MATRIX[1].xyz);
}

void fragment() {
	float phase = UV.x * TAU * 6.0 + along * pitch;
	float groove = smoothstep(-0.9, 0.1, sin(phase));
	groove = mix(groove, 0.7, smoothstep(0.6, 2.0, fwidth(phase)));
	ALBEDO = steel * mix(0.35, 1.0, groove);
	ROUGHNESS = 0.55;
	METALLIC = 0.4;
}
