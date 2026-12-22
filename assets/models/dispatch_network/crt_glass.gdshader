shader_type spatial;
// Phosphor glass for the network's tubes. The page is a SubViewport texture.

uniform sampler2D page : source_color, filter_linear, repeat_disable;
uniform float power : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	ALBEDO = vec3(0.010, 0.022, 0.016);
	ROUGHNESS = 0.16;
	EMISSION = texture(page, UV).rgb * power;
}
