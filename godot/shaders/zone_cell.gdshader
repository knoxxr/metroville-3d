shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Zoning grid cell: per-instance color (rgb) and alpha (a). Draws a crisp outlined square.

void fragment() {
	vec2 uv = UV;
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	float border = 1.0 - smoothstep(0.045, 0.085, edge);
	vec3 c = COLOR.rgb;
	float fill_a = COLOR.a * 0.55;
	ALBEDO = mix(c, mix(c, vec3(1.0), 0.35), border);
	ALPHA = clamp(mix(fill_a, min(1.0, COLOR.a + 0.35), border), 0.0, 1.0);
}
