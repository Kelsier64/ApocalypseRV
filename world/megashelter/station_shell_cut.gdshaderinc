// The rooms of a relay station, as StationShellCut binds them.
uniform int cut_count = 0;
uniform vec3 cut_low[32];
uniform vec3 cut_high[32];
uniform int cut_round[32]; // 1 for the square around a round room.
uniform int cut_torn = 0; // The first ones are open to the sky.

bool in_station_cut(int i, vec3 p) {
	if (any(lessThan(p, cut_low[i])) || any(greaterThan(p, cut_high[i]))) return false;
	if (cut_round[i] == 0) return true;
	vec2 away = p.xz - (cut_low[i].xz + cut_high[i].xz) * 0.5;
	float radius = (cut_high[i].x - cut_low[i].x) * 0.5;
	return dot(away, away) < radius * radius;
}

bool in_station_room(vec3 p) {
	for (int i = 0; i < cut_count; i++) {
		if (in_station_cut(i, p)) return true;
	}
	return false;
}

bool in_whole_station_room(vec3 p) {
	for (int i = cut_torn; i < cut_count; i++) {
		if (in_station_cut(i, p)) return true;
	}
	return false;
}
