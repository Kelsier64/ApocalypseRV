// Large damage: rough ellipsoids missing from a building, in its local frame.
// MegashelterRuin.distance() computes the same surface on the CPU; keep both alike.
uniform int bite_count = 0;
uniform vec3 bite_at[3];
uniform vec3 bite_size[3];
uniform float bite_floor[3]; // The collapse stopped at this height.
uniform vec3 bite_origin = vec3(0.0); // Of a mesh that is not in the building's own frame.

float bite_wave(float v) {
	return abs(fract(v) - 0.5) * 4.0 - 1.0;
}

// Straight-edged waves, so the outline breaks in facets instead of curves.
float bite_fracture(vec3 p) {
	return 0.5 * bite_wave(dot(p, vec3(0.071, 0.043, 0.037)) + 0.3)
		+ 0.3 * bite_wave(dot(p, vec3(-0.13, 0.11, 0.17)) + 0.1)
		+ 0.2 * bite_wave(dot(p, vec3(0.31, 0.27, -0.37)))
		+ 0.12 * bite_wave(dot(p, vec3(0.83, -0.71, 0.77)));
}

// Negative where material is missing. Every floor passes its own phase.
float bite_distance(vec3 p, float phase) {
	float nearest = 1000.0;
	float rough = 0.2 * bite_fracture(p + vec3(phase * 7.3));
	for (int i = 0; i < bite_count; i++) nearest = min(nearest, max(length((p - bite_at[i]) / bite_size[i]) - 1.0 + rough, (bite_floor[i] - p.y) / min(bite_size[i].y, 15.0))); // MegashelterRuin.TALL
	return nearest;
}
