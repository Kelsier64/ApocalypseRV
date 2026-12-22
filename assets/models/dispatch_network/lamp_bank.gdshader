shader_type spatial;
// The machine wall's indicator lamps. UV2.x is the lamp's number.

uniform vec3 ink : source_color = vec3(0.62, 0.91, 0.78);
uniform vec3 amber : source_color = vec3(1.0, 0.55, 0.12);
uniform float clock = 0.0; // Stop it and every relay holds.
uniform float awake = 1.0; // Share of the lamps that have come up, in order.
uniform float count = 214.0;

varying flat float number;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	number = floor(UV2.x + 0.5);
}

void fragment() {
	float kind = hash(number + 1.0);
	vec3 tint = hash(number + 7.0) < 0.24 ? amber : ink;
	ALBEDO = tint * 0.05;
	ROUGHNESS = 0.4;
	bool on = kind > 0.25;
	// A third of the lit lamps follow a relay; the rest hold.
	if (kind > 0.72) on = hash(number + floor(clock * mix(1.2, 4.5, hash(number + 3.0)))) > 0.45;
	EMISSION = on && number < awake * count ? tint * mix(0.5, 1.7, hash(number + 5.0)) : vec3(0.0);
}
