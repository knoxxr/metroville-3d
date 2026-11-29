shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Foamy V-shaped boat wake fading behind the hull
varying vec3 v_world;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}
void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float along = UV.y;
	float across = abs(UV.x - 0.5) * 2.0;
	float edge = smoothstep(0.55, 0.95, across) + smoothstep(0.25, 0.0, across) * (1.0 - along) * 0.8;
	float n = vnoise(v_world.xz * 0.7 + TIME * vec2(0.4, -0.3));
	ALBEDO = vec3(0.92, 0.96, 1.0);
	ALPHA = clamp(edge * (1.0 - along) * (0.35 + 0.65 * n), 0.0, 1.0) * 0.75;
}
