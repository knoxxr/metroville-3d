shader_type sky;
render_mode use_debanding;

// Procedural atmospheric sky: gradient + sun disk/halo + drifting fbm cumulus + night stars

uniform vec3 zenith_color : source_color = vec3(0.16, 0.40, 0.78);
uniform vec3 horizon_color : source_color = vec3(0.66, 0.80, 0.94);
uniform vec3 ground_color : source_color = vec3(0.34, 0.38, 0.36);
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.86, 0.62);
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_shadow_color : source_color = vec3(0.56, 0.62, 0.72);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.46;
uniform float cloud_time = 0.0;
uniform float night = 0.0;
uniform float sunset = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(11.7, 3.1);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;

	// Base atmosphere gradient (+ subtle horizon brightening)
	float up = clamp(h, 0.0, 1.0);
	vec3 col = mix(horizon_color, zenith_color, pow(up, 0.5));
	col += horizon_color * 0.10 * exp(-abs(h) * 18.0);
	col = mix(col, ground_color, smoothstep(0.0, -0.12, h));

	vec3 sdir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	float sd = max(dot(d, sdir), 0.0);
	float day = 1.0 - night;

	// Mie halo + warm horizon band toward the sun at golden hour
	col += sun_glow_color * (pow(sd, 6.0) * (0.18 + 0.5 * sunset) + pow(sd, 48.0) * 0.45) * day;
	col += sun_glow_color * sunset * 0.35 * exp(-abs(h) * 9.0) * pow(sd, 2.0);

	if (!AT_CUBEMAP_PASS) {
		// Sun disk
		float disk = smoothstep(0.99955, 0.99975, sd);
		col += sun_glow_color * disk * 18.0 * day;

		// Stars
		if (night > 0.01 && h > 0.0) {
			vec2 sp = d.xz / (d.y + 0.35) * 220.0;
			float s = hash12(floor(sp));
			float star = step(0.9965, s) * smoothstep(0.5, 0.0, length(fract(sp) - 0.5));
			col += vec3(star) * night * 1.6 * smoothstep(0.0, 0.25, h);
		}
	}

	// Cumulus clouds projected onto a high cloud plane
	if (h > 0.0) {
		vec2 cuv = d.xz / (h + 0.12) * 1.25 + vec2(cloud_time, cloud_time * 0.35);
		float base = fbm(cuv * 0.9);
		float detail = fbm(cuv * 3.2 + vec2(cloud_time * 1.7, 0.0));
		float dens = base * 0.75 + detail * 0.35;
		float cov = 1.0 - cloud_coverage;
		float cloud = smoothstep(cov - 0.02, cov + 0.26, dens);
		// self-shadow by sampling toward the sun
		vec2 to_sun = normalize(sdir.xz + vec2(1e-4)) * 0.08;
		float dens2 = fbm((cuv + to_sun) * 0.9) * 0.75 + detail * 0.35;
		float shade = clamp((dens2 - dens) * 4.0 + 0.6, 0.0, 1.0);
		vec3 lit = mix(cloud_shadow_color, cloud_lit_color, shade);
		lit += sun_glow_color * pow(sd, 10.0) * 0.6 * day;
		lit *= mix(1.0, 0.18, night);
		float fade = smoothstep(0.0, 0.14, h);
		col = mix(col, lit, cloud * fade * 0.92);
	}

	COLOR = col;
}
