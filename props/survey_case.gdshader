shader_type spatial;

// Soft reflected instrument light keeps the moulded edges legible in the cab.
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.72;
	EMISSION = COLOR.rgb * 0.32;
}
