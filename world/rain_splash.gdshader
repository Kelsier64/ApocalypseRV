shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;
uniform float ring_radius;
uniform vec2 ring_width;
uniform float spoke_count;
uniform float spoke_power;
uniform vec2 spoke_range;
uniform vec3 splash_albedo;
uniform float splash_roughness;
uniform float splash_backlight;
uniform float splash_opacity;
varying float age;
void vertex() {
	age = INSTANCE_CUSTOM.r;
}
void fragment() {
	float radius = length(UV - vec2(0.5));
	float ring = 1.0 - smoothstep(ring_width.x, ring_width.y, abs(radius - ring_radius));
	float spokes = spoke_range.x + spoke_range.y * pow(abs(sin(atan(UV.y - 0.5, UV.x - 0.5) * spoke_count)), spoke_power);
	ALBEDO = splash_albedo;
	ROUGHNESS = splash_roughness;
	BACKLIGHT = vec3(splash_backlight);
	ALPHA = ring * spokes * (1.0 - age) * splash_opacity;
}
