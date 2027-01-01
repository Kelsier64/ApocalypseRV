// The rooms of a relay station, as StationShellCut binds them.
uniform int cut_count = 0;
uniform vec3 cut_low[32];
uniform vec3 cut_high[32];
uniform int cut_torn = 0; // The first ones are open to the sky.

bool in_station_room(vec3 p) {
	for (int i = 0; i < cut_count; i++) {
		if (all(greaterThan(p, cut_low[i])) && all(lessThan(p, cut_high[i]))) return true;
	}
	return false;
}

bool in_whole_station_room(vec3 p) {
	for (int i = cut_torn; i < cut_count; i++) {
		if (all(greaterThan(p, cut_low[i])) && all(lessThan(p, cut_high[i]))) return true;
	}
	return false;
}
