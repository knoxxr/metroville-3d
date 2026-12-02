shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Walking people: limbs swing around hip / shoulder (UV.x = limb id), surfaces coloured per instance (UV.y).
// INSTANCE_CUSTOM: rgb = shirt colour, a = gait phase (0..1). Instance COLOR: rgb = trousers, a = gait amount (0 standing, 1 walking).
global uniform float city_night;

varying flat float v_surf;
varying vec3 v_shirt;
varying vec3 v_pants;
varying float v_tone;

const vec3 SKINS[4] = vec3[](vec3(0.93, 0.76, 0.62), vec3(0.86, 0.68, 0.53), vec3(0.78, 0.60, 0.46), vec3(0.95, 0.80, 0.68));
const vec3 HAIRS[4] = vec3[](vec3(0.06, 0.05, 0.05), vec3(0.18, 0.12, 0.08), vec3(0.10, 0.08, 0.07), vec3(0.55, 0.52, 0.50));

void vertex() {
	float limb = UV.x;
	v_surf = UV.y;
	v_shirt = INSTANCE_CUSTOM.rgb;
	v_pants = COLOR.rgb;
	float gait = COLOR.a;
	float ph = INSTANCE_CUSTOM.a * 6.2831;
	v_tone = fract(INSTANCE_CUSTOM.a * 7.13);
	float cyc = TIME * 6.3 + ph;              // ~1 stride per second
	float swing = sin(cyc) * 0.5 * gait;
	vec3 v = VERTEX;
	if (limb > 0.5 && limb < 2.5) {
		// legs: rotate around the hip (x axis); knee bend lifts the shin on the back swing
		float a = (limb < 1.5) ? swing : -swing;
		vec3 pv = v - vec3(0.0, 0.88, 0.0);
		float c = cos(a), s = sin(a);
		pv = vec3(pv.x, pv.y * c - pv.z * s, pv.y * s + pv.z * c);
		v = pv + vec3(0.0, 0.88, 0.0);
		if (VERTEX.y < 0.5) {
			v.z -= max(0.0, -a) * 0.18;
			v.y += max(0.0, -a) * 0.06;
		}
	} else if (limb > 2.5) {
		// arms swing opposite to the leg on the same side
		float a = ((limb < 3.5) ? -swing : swing) * 0.8;
		vec3 pv = v - vec3(0.0, 1.42, 0.0);
		float c = cos(a), s = sin(a);
		pv = vec3(pv.x, pv.y * c - pv.z * s, pv.y * s + pv.z * c);
		v = pv + vec3(0.0, 1.42, 0.0);
	}
	// body bob and a slight sway
	v.y += abs(cos(cyc)) * 0.035 * gait;
	v.x += sin(cyc) * 0.015 * gait * step(0.8, VERTEX.y);
	VERTEX = v;
}

void fragment() {
	int s = int(v_surf + 0.5);
	int k = int(v_tone * 3.99);
	vec3 col;
	float rough = 0.8;
	if (s == 0) { col = SKINS[k]; rough = 0.6; }
	else if (s == 1) { col = v_shirt; }
	else if (s == 2) { col = v_pants; }
	else if (s == 3) { col = HAIRS[k]; rough = 0.5; }
	else if (s == 4) { col = vec3(0.08, 0.08, 0.09) + vec3(0.8) * step(0.75, v_tone); rough = 0.4; }
	else { col = mix(v_shirt * 0.45, vec3(0.12, 0.14, 0.2), 0.6); }
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
}
