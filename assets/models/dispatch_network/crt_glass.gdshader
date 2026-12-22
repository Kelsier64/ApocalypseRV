shader_type spatial;
// Phosphor glass for the network's tubes. The page is a SubViewport texture.

uniform sampler2D page : source_color, filter_linear, repeat_disable;
uniform float power : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	ALBEDO = vec3(0.010, 0.022, 0.016);
	// Etched face: a room lamp leaves a dull sheen instead of a spot that hides the words.
	ROUGHNESS = 0.34;
	SPECULAR = 0.12;
	EMISSION = texture(page, UV).rgb * power;
}
