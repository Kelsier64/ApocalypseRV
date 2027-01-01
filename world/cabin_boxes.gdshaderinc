// The boxes under working RV roofs, which outdoor air stays out of. WeatherMist.keep_out fills these.
// World to box rows (origin in w) and half sizes.
uniform int cabin_count = 0;
uniform vec4 cabin_x[16];
uniform vec4 cabin_y[16];
uniform vec4 cabin_z[16];
uniform vec3 cabin_half[16];

// Metres from the point to the nearest cabin: 0 inside one, never more than `limit`.
float outside_cabins(vec3 p, float limit) {
	float nearest = limit;
	for (int i = 0; i < min(cabin_count, 16); i++) {
		vec4 point = vec4(p, 1.0);
		vec3 beyond = abs(vec3(dot(cabin_x[i], point), dot(cabin_y[i], point), dot(cabin_z[i], point))) - cabin_half[i];
		nearest = min(nearest, length(max(beyond, vec3(0.0))));
	}
	return nearest;
}
