shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;

// Coverage radius / brush ring drawn on top of the terrain (plane mesh scaled to radius)
uniform vec4 ring_color : source_color = vec4(0.35, 0.85, 1.0, 0.9);
uniform float fill_alpha = 0.12;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float px = fwidth(r) * 1.5;
	float ring = smoothstep(1.0 - 0.035 - px, 1.0 - 0.035, r) * (1.0 - smoothstep(1.0 - px, 1.0, r));
	float dash = step(0.5, fract(atan(p.y, p.x) * 9.549));
	ALBEDO = ring_color.rgb;
	ALPHA = max(ring * ring_color.a * mix(0.55, 1.0, dash), fill_alpha * (0.4 + 0.6 * r * r));
}
