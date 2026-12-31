// Same local boxes as RelayShellCut. A zero-size default leaves room materials alone.
uniform vec3 cut_min0;
uniform vec3 cut_max0;
uniform vec3 cut_min1;
uniform vec3 cut_max1;
uniform vec3 cut_min2;
uniform vec3 cut_max2;

bool inside_cut(vec3 p, vec3 low, vec3 high) {
	return all(greaterThan(p, low)) && all(lessThan(p, high));
}

bool relay_opening(vec3 p) {
	return inside_cut(p, cut_min0, cut_max0) || inside_cut(p, cut_min1, cut_max1)
		|| inside_cut(p, cut_min2, cut_max2);
}
