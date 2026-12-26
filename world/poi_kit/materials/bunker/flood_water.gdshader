shader_type spatial;
render_mode cull_disabled;
#include "ripple.gdshaderinc"
#include "reflection.gdshaderinc"
// Water that has stood for decades: a wrinkled grey-green skin over black water,
// with froth along the walls and an oily shine where the skin is torn.
// Light that gets through a gap in the skin comes back off a shallow floor as a faint
// brown glow. A pit returns nothing, so there the gap stays black. The skin hides both.
uniform sampler2D film_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D fold_noise : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cell_noise : repeat_enable, filter_linear_mipmap_anisotropic;
// The clock reading when something last pushed the skin aside, over the room's plan.
uniform sampler2D parted : repeat_disable, filter_linear;
uniform vec2 room_size = vec2(6.0);
uniform float clock = 0.0;
uniform float close_seconds = 7.0;
// Plan position, time of footfall and radius. Zero radius is unused.
uniform vec4 bubbles[4];
// Room-local centre, time of impact, strength. Old rings die out in place.
uniform vec4 ripples[16];
// Horizontal boot velocity at impact, in the same room-local axes.
uniform vec2 pushes[16];
// Where the toe spray lands, time of arrival, droplet diameter.
uniform vec4 impacts[24];
uniform float last_kick = -10.0;
// Where ceiling leaks land, time of arrival, strength.
uniform vec4 drips[8];
// Water falling through the whole ceiling, 0 to 1.
uniform float rain = 0.0;
uniform vec3 water : source_color = vec3(0.045, 0.056, 0.052);
// What the murk leaves of light from the bed, and how fast depth swallows it, per metre.
uniform vec3 silt : source_color = vec3(0.74, 0.80, 0.55);
uniform float bed_glow = 1.5;
uniform vec3 murk = vec3(9.0, 8.0, 11.0);
const int BED_TAPS = 7;
uniform vec3 skin_dark : source_color = vec3(0.14, 0.17, 0.105);
uniform vec3 skin_pale : source_color = vec3(0.32, 0.36, 0.23);
uniform vec3 froth_color : source_color = vec3(0.56, 0.51, 0.37);
varying vec2 plan;
varying vec2 ground;
varying vec3 swell;
varying vec2 transport;

vec2 drift(vec2 p) {
	return p + (vec2(texture(film_noise, p * 0.19).r, texture(film_noise, p * 0.19 + 0.41).r) - 0.5) * 0.7;
}

float scatter(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

// Rings from drops landing all over: every cell of two offset grids takes one at a time.
vec3 rain_rings(vec2 p) {
	const float CELL = 0.33;
	const float LIFE = 0.62;
	vec3 total = vec3(0.0);
	for (int layer = 0; layer < 2; layer++) {
		vec2 q = p / CELL + float(layer) * vec2(13.37, 7.61);
		vec2 base = floor(q);
		for (int i = 0; i < 9; i++) {
			vec2 cell = base + vec2(float(i % 3), float(i / 3)) - 1.0;
			float beat = clock / LIFE + scatter(cell + 3.7) * 9.0;
			vec2 drop = cell + floor(beat) * vec2(1.7, 2.3);
			float age = fract(beat) * LIFE;
			vec2 at = cell + vec2(scatter(drop), scatter(drop + 31.0));
			float strength = 0.4 + 0.6 * scatter(drop + 57.0);
			total += packet((q - at) * CELL, 0.008 + age * 0.5, 0.026 + age * 0.05,
				strength * 0.0062 * (1.0 - smoothstep(0.0, LIFE, age)));
		}
	}
	return total;
}

// Wrinkles where the skin has bunched up, in metres.
float folds(vec2 p) {
	vec2 q = drift(p);
	float bunched = smoothstep(0.35, 0.7, texture(film_noise, p * 0.21 + 0.13).r);
	return texture(fold_noise, q * vec2(0.34, 0.17)).r * mix(0.004, 0.024, bunched) + texture(fold_noise, q.yx * 0.8 + 0.6).r * mix(0.001, 0.004, bunched);
}

// Light coming back from the bed. Silt drifts in the water, so the view is torn and
// smeared, and the rim of a pit never shows as a clean line.
vec3 bed_light(vec2 p, vec2 slope, vec3 surface, float level, mat4 view, mat4 projection, mat4 inverse_projection, mat4 inverse_view) {
	vec2 torn = vec2(texture(film_noise, p * 0.83 + 0.17).r, texture(film_noise, p * 0.77 + 0.63).r) - 0.5;
	vec2 fray = vec2(texture(fold_noise, p * 1.1 + 0.4).r, texture(fold_noise, p.yx * 1.2 + 0.7).r) - 0.5;
	vec2 aside = torn * 0.55 + fray * 0.10 + slope * 0.09;
	vec3 total = vec3(0.0);
	float seen = 0.0;
	for (int i = 0; i < BED_TAPS; i++) {
		float turn = float(i) * 2.4;
		vec2 tap = aside + vec2(cos(turn), sin(turn)) * 0.09 * sqrt(float(i) / float(BED_TAPS - 1));
		vec4 clip = projection * vec4(surface + (view * vec4(tap.x, 0.0, tap.y, 0.0)).xyz, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (clip.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) continue;
		vec3 bed = view_position(uv, textureLod(depth_texture, uv, 0.0).r, inverse_projection);
		float sunk = level - (inverse_view * vec4(bed, 1.0)).y;
		// Something standing in the water is not the bed.
		if (sunk < 0.0) continue;
		total += textureLod(screen_texture, uv, 1.5).rgb * exp(-murk * sunk);
		seen += 1.0;
	}
	return total / max(seen, 1.0) * silt * bed_glow * mix(0.7, 1.2, texture(film_noise, p * 0.55 + 0.29).r);
}

void vertex() {
	plan = VERTEX.xz;
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	swell = vec3(0.0);
	transport = vec2(0.0);
	vec2 irregular = vec2(textureLod(film_noise, ground * 0.34, 0.0).r,
		textureLod(film_noise, ground * 0.49 + 0.51, 0.0).r) - 0.5;
	for (int i = 0; i < 16; i++) {
		vec4 wave = ripples[i];
		float age = clock - wave.z;
		if (wave.w <= 0.0 || age < 0.0 || age >= 1.85) continue;
		vec2 delta = plan - wave.xy;
		float fade = wave.w * (1.0 - smoothstep(0.0, 1.85, age)) / (1.0 + 2.5 * age);
		// The heel and shins leave overlapping ripples at their actual contacts.
		swell += packet(delta + irregular * 0.05, 0.12 + age * 1.24, 0.155 + age * 0.08, fade * 0.019);
		vec2 push = pushes[i];
		float speed = length(push);
		if (speed < 0.1 || age >= 1.2) continue;
		// Water thrown forward spreads to either side of the toe. Momentum
		// dissipates quickly, leaving the waves to travel on at their own speed.
		vec2 dir = push / speed;
		float drive = min(speed / 3.1, 1.2);
		float carry = drive * (1.0 - exp(-3.7 * age));
		vec2 side = vec2(dir.y, -dir.x);
		// Vary the fan with the film at the contact, stable for the whole stride.
		float bias = textureLod(film_noise, wave.xy * 0.37, 0.0).r - 0.5;
		vec2 front = delta - (dir * 2.39 + side * bias * 0.86) * carry + irregular * (0.09 + 0.19 * carry);
		float forward = dot(dir, front) / max(length(front), 0.05);
		float fan = smoothstep(-0.08, 0.80, forward);
		float spread = 0.24 + age * 1.52;
		float flank = dot(front, side) / spread;
		float split = smoothstep(0.05, 0.65, abs(flank + irregular.y));
		float lift = drive * fan * (1.0 - smoothstep(0.25, 0.94, age));
		swell += packet(front, spread + split * 0.13, 0.22 + age * 0.16,
			0.051 * lift * (0.65 + irregular.x + split * 0.37));
		// Film briefly gathers at the shoulders, then drifts back into the wake.
		float swept = 1.0 - smoothstep(0.0, spread, length(front));
		transport += front * swept * drive * 0.52 * (1.0 - smoothstep(0.26, 1.2, age));
	}
	VERTEX.y += clamp(swell.z, -0.032, 0.062);
}

void fragment() {
	vec3 behind = view_position(SCREEN_UV, textureLod(depth_texture, SCREEN_UV, 0.0).r, INV_PROJECTION_MATRIX);
	float contact = distance(behind, VERTEX);
	vec2 wave = swell.xy;
	float churn = 0.0;
	// Small waves spread from each returning drop, after it touches down.
	int count = clock - last_kick < 1.4 ? 24 : 0;
	for (int i = 0; i < count; i++) {
		vec4 hit = impacts[i];
		float age = clock - hit.z;
		if (hit.w <= 0.0 || age < 0.0 || age > 0.8) continue;
		vec2 delta = plan - hit.xy;
		if (dot(delta, delta) > 1.0) continue;
		vec3 ring = packet(delta, 0.028 + age * 1.18, 0.077 + age * 0.096,
			hit.w * 0.92 * (1.0 - smoothstep(0.0, 0.8, age)) / (1.0 + age * 3.0));
		wave += ring.xy;
		churn += abs(ring.z) * 38.0;
	}
	for (int i = 0; i < 8; i++) {
		vec3 ring = drip_ring(plan, drips[i], clock);
		wave += ring.xy;
		churn += abs(ring.z) * 14.0;
	}
	if (rain > 0.0) {
		vec3 ring = rain_rings(plan) * rain;
		wave += ring.xy;
		churn += abs(ring.z) * 34.0;
	}
	vec2 surge = (MODEL_MATRIX * vec4(wave.x, 0.0, wave.y, 0.0)).xz;
	vec2 flow = (MODEL_MATRIX * vec4(transport.x, 0.0, transport.y, 0.0)).xz;
	vec2 p = ground - flow - surge * 0.055;
	vec2 to_wall = room_size * 0.5 - abs(plan);
	float wall = min(to_wall.x, to_wall.y);
	float corner = length(max(vec2(0.0), 1.1 - to_wall));

	float broad = texture(film_noise, p * 0.13).r;
	float ragged = texture(film_noise, p * 0.67 + 0.37).r;
	float fine = texture(fold_noise, p * 0.9 + 0.2).r;
	// Thin slicks between rafts of scum still reflect the room.
	float cover = broad * 0.65 + ragged * 0.35 + (fine - 0.5) * 0.11 + (1.0 - smoothstep(0.0, 0.8, wall)) * 0.17;
	// Falling water leaves the skin in rags along the walls.
	cover -= rain * 0.2;
	float skin = smoothstep(0.49, 0.67, cover);
	float crest = max(swell.z * 24.0, 0.0) + churn;
	float trough = max(-swell.z * 48.0, 0.0) + length(surge) * 0.6 + length(flow) * 3.5;
	float lip = smoothstep(0.48, 0.51, cover) * (1.0 - smoothstep(0.51, 0.54, cover));

	// Footsteps tear it. The tear closes from its edges in.
	vec2 trail = plan - wave * 0.035 + (vec2(ragged, fine) - 0.5) * 0.12;
	float healed = (clock - texture(parted, trail / room_size + 0.5).r) / close_seconds;
	float edge = healed + (ragged - 0.5) * 0.7 + (fine - 0.5) * 0.42;
	float tear = (1.0 - smoothstep(0.45, 0.92, edge)) * (1.0 - smoothstep(0.8, 1.0, healed));
	lip = lip * (1.0 - tear) + 4.0 * tear * (1.0 - tear) * skin;
	float broken_skin = skin * tear;
	skin -= broken_skin;
	skin *= 1.0 - smoothstep(0.0, 0.75, trough);

	float cells = texture(cell_noise, p * 0.95).r;
	float beads = texture(cell_noise, p * 1.25 + 0.3).r;
	float froth_at = smoothstep(0.30, 0.0, wall + (ragged - 0.5) * 0.5) + smoothstep(0.75, 1.35, corner + (broad - 0.5) * 0.8)
		+ smoothstep(0.70, 0.80, texture(film_noise, p * 0.29 + 0.71).r) * 0.7;
	float froth = clamp(froth_at, 0.0, 1.0) * (1.0 - tear);
	// Scum clings around whatever stands in the water.
	froth = max(froth, (1.0 - smoothstep(0.02, 0.055, contact)) * 0.8);
	froth *= smoothstep(0.25, 0.75, froth + (ragged - 0.5));
	// Floating scraps crowd together on the front of the wave.
	froth = max(froth, smoothstep(0.06, 0.95, crest) * smoothstep(0.38, 0.76, ragged + (fine - 0.5) * 0.94) * 0.57);

	float mottle = texture(film_noise, p * 0.47 + 0.55).r;
	vec3 skin_color = mix(skin_dark, skin_pale, smoothstep(0.34, 0.74, mottle * 0.85 + ragged * 0.15));
	// Brown rot and small pale colonies break up the green.
	skin_color = mix(skin_color, vec3(0.060, 0.038, 0.014), smoothstep(0.52, 0.78, texture(film_noise, p * 0.31 + 0.9).r) * 0.75);
	float colony = smoothstep(0.30, 0.14, cells) * smoothstep(0.55, 0.66, texture(film_noise, p * 0.38 + 0.23).r);
	skin_color = mix(skin_color, skin_pale * 1.35, colony * 0.7);
	// Slime gathers dark in the creases.
	float crease = texture(fold_noise, drift(p) * vec2(0.34, 0.17)).r;
	skin_color *= mix(0.55, 1.08, smoothstep(0.10, 0.62, crease)) * mix(0.90, 1.04, fine);

	const float APART = 0.012;
	float height = folds(p);
	vec2 slope = vec2(folds(p + vec2(APART, 0.0)) - height, folds(p + vec2(0.0, APART)) - height) / APART * skin * 0.24;
	// Froth is a crust of small domes.
	vec2 dome = vec2(texture(cell_noise, (p + vec2(0.006, 0.0)) * 1.25 + 0.3).r, texture(cell_noise, (p + vec2(0.0, 0.006)) * 1.25 + 0.3).r) - beads;
	slope = mix(slope, dome * 2.0, froth);
	vec2 sway = vec2(texture(film_noise, p * 0.43 + clock * 0.012).r, texture(film_noise, p * 0.6 + 0.5 - clock * 0.009).r) - 0.5;
	vec2 ruffle = vec2(texture(film_noise, p * 1.3 + clock * 0.13).r, texture(film_noise, p * 1.26 - clock * 0.17).r) - 0.5;
	float agitation = min(1.0, length(surge) * 1.8 + length(flow) * 4.5);
	slope += sway * 0.032 + surge * mix(1.4, 1.1, skin) + ruffle * agitation * 0.55;

	vec3 color = mix(water, skin_color, skin);
	color = mix(color, skin_pale, lip * 0.32);
	color = mix(color, froth_color * mix(0.50, 1.05, smoothstep(0.10, 0.55, beads)), froth * 0.8);
	float rough = mix(mix(0.06, mix(0.21, 0.33, mottle), skin), 0.30, froth);
	rough = mix(rough, 0.27, agitation);
	float solid = max(skin, froth);

	// A little trapped air escapes only where the boot tore through film.
	for (int i = 0; i < 4; i++) {
		vec4 bubble = bubbles[i];
		float age = clock - bubble.z;
		float lifetime = 0.35 + 18.0 * bubble.w;
		if (bubble.w <= 0.0 || age >= lifetime || broken_skin < 0.04) continue;
		vec2 from = plan - bubble.xy;
		float radius = bubble.w * smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(lifetime - 0.06, lifetime, age));
		float r = length(from) / max(radius, 0.001);
		if (r >= 1.0) continue;
		vec2 radial = (MODEL_MATRIX * vec4(from.x, 0.0, from.y, 0.0)).xz;
		slope = -radial / max(radius, 0.001) * (0.6 + r * r);
		float rim = smoothstep(0.72, 0.96, r);
		color = mix(mix(color, water * 1.6 + skin_dark * 0.25, 0.65), skin_pale, rim * 0.5);
		rough = 0.08;
		solid = 0.55;
	}

	vec3 tilt = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(FRONT_FACING ? tilt : -tilt, 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = rough;
	SPECULAR = 0.5;

	vec3 view = normalize(VERTEX);
	float facing = clamp(dot(-view, NORMAL), 0.0, 1.0);
	// A thin oil film colours the open water, strongest at the edge of the skin.
	float film = texture(film_noise, p * 0.41 + sway * 0.05).r * 2.2 + facing * 0.7 + broad;
	vec3 oil = mix(vec3(0.5), 0.5 + 0.5 * cos(6.2832 * (film + vec3(0.0, 0.33, 0.67))), 0.55);
	float oily = smoothstep(0.45, 0.70, texture(film_noise, p * 0.26 + 0.05).r);
	ALBEDO += oil * oily * 0.006 * (1.0 - solid);

	vec3 mirrored = vec3(0.0);
	vec3 ray = reflect(view, NORMAL);
	// Even a steep ripple must never pick up the floor or the pit below.
	if (FRONT_FACING && froth < 0.9 && (INV_VIEW_MATRIX * vec4(ray, 0.0)).y > 0.0)
		mirrored = trace_reflection(VERTEX, ray, 0.012 + 0.10 * solid, MODEL_MATRIX[3].y, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float fresnel = mix(0.22, 0.98, pow(1.0 - facing, 2.2));
	EMISSION = mirrored * mix(vec3(1.0), oil * 1.5, oily * 0.25) * fresnel * (1.0 - 0.72 * solid);
	if (FRONT_FACING && solid < 0.99) {
		EMISSION += bed_light(p, slope, VERTEX, MODEL_MATRIX[3].y, VIEW_MATRIX, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)
			* (1.0 - fresnel) * (1.0 - solid);
	}
	// Only the line where something breaks the surface is soft.
	ALPHA = smoothstep(0.0, 0.012, contact);
}
