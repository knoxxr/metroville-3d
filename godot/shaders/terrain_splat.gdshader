shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float water_level = 16.0;
uniform vec3 meadow_col_a : source_color = vec3(0.29, 0.41, 0.14);
uniform vec3 meadow_col_b : source_color = vec3(0.18, 0.31, 0.10);
uniform vec3 dry_col : source_color = vec3(0.46, 0.45, 0.24);
uniform vec3 highland_col : source_color = vec3(0.34, 0.38, 0.22);
uniform vec3 cliff_col_a : source_color = vec3(0.46, 0.44, 0.41);
uniform vec3 cliff_col_b : source_color = vec3(0.26, 0.26, 0.27);
uniform vec3 sand_col : source_color = vec3(0.74, 0.66, 0.50);
uniform vec3 snow_col : source_color = vec3(0.90, 0.93, 0.97);
uniform vec2 city_center = vec2(8192.0, 8192.0);
uniform vec3 forest_col : source_color = vec3(0.10, 0.22, 0.09);
uniform float real_map = 0.0;   // 1 on real-city maps: forested mountains everywhere, no generic farm patchwork or mudflats
uniform vec3 mudflat_col : source_color = vec3(0.42, 0.38, 0.32);

// GPU displacement from the 16 m height grid (flat chunk meshes; border vertices with y = -1 are skirts)
uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform bool use_heightmap = false;
uniform float grid_step = 16.0;
uniform int grid_n = 1025;

// Map mode: topographic tint, contour lines and land-tile ownership (R = owned, G = purchasable)
uniform float map_mode = 0.0;
uniform sampler2D tiles_tex : filter_nearest, repeat_disable;
uniform float tile_size = 1024.0;

// Info-view heat map overlay (covers the whole 4096m world)
uniform sampler2D overlay_tex : source_color, filter_linear, repeat_disable;
uniform float overlay_strength = 0.0;
uniform float world_size = 16384.0;

// Engine-generated detail maps (FastNoiseLite NoiseTexture2D)
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_detail : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec2 cloud_offset;
global uniform vec4 season;   // x blossom, y autumn, z snow cover, w winter dormancy
global uniform float cloud_shadow;
global uniform float low_gfx;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		v += a * vnoise(p);
		p = p * 2.08 + vec2(17.3, 9.2);
		a *= 0.5;
	}
	return v;
}

float grid_h(ivec2 g) {
	return texelFetch(height_tex, clamp(g, ivec2(0), ivec2(grid_n - 1)), 0).r;
}

void vertex() {
	if (use_heightmap) {
		vec3 wp0 = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
		ivec2 gi = ivec2(round(wp0.xz / grid_step));
		float hc = grid_h(gi);
		float hl = grid_h(gi - ivec2(1, 0));
		float hr = grid_h(gi + ivec2(1, 0));
		float hd = grid_h(gi - ivec2(0, 1));
		float hu = grid_h(gi + ivec2(0, 1));
		float skirt = VERTEX.y < -0.5 ? 30.0 : 0.0;
		VERTEX.y = hc - skirt - MODEL_MATRIX[3].y;
		NORMAL = normalize(vec3(hl - hr, 2.0 * grid_step, hd - hu));
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float wet_guard(float h) {
	return 1.0 - smoothstep(16.2, 17.5, h);
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	float h = v_world_pos.y;
	float up = clamp(v_world_norm.y, 0.0, 1.0);
	float cam_d = length(CAMERA_POSITION_WORLD - v_world_pos);

	float macro = low_gfx > 0.5 ? vnoise(xz * 0.0055) : fbm(xz * 0.0055);
	float mid = low_gfx > 0.5 ? vnoise(xz * 0.028) : fbm(xz * 0.028);
	float micro = low_gfx > 0.5 ? 0.5 : vnoise(xz * 0.31);

	// Lush meadow with sun-dried patches and soft clover clumps
	vec3 grass = mix(meadow_col_b, meadow_col_a, smoothstep(0.25, 0.75, macro));
	if (low_gfx < 0.5) {
		float micro2 = vnoise(xz * 1.7);
		float dry = smoothstep(0.58, 0.78, fbm(xz * 0.011 + 31.0)) * 0.75;
		grass = mix(grass, dry_col, dry);
		float near_f = smoothstep(380.0, 40.0, cam_d);
		float clover = smoothstep(0.55, 0.8, vnoise(xz * 0.09 + 13.0)) * 0.12;
		float blades = (vnoise(xz * vec2(2.1, 1.7)) - 0.5) * 0.14 * smoothstep(160.0, 30.0, cam_d);
		grass *= 0.84 + 0.26 * mid + 0.12 * (micro - 0.5) - clover + (0.08 * (micro2 - 0.5) + blades) * near_f;
	} else {
		grass *= 0.88 + 0.22 * mid;
	}
	// Seasons: golden autumn meadows, straw-coloured dormant winter grass, fresh spring green
	grass = mix(grass, grass * vec3(1.45, 1.05, 0.55) + vec3(0.05, 0.02, 0.0), season.y * 0.55);
	grass = mix(grass, vec3(0.50, 0.45, 0.33) * (0.85 + 0.3 * mid), season.w * 0.7);

	// Countryside farmland patchwork far from downtown
	float dc = length(xz - city_center);
	float farm_mask = (1.0 - low_gfx) * smoothstep(2000.0, 2600.0, dc) * smoothstep(90.0, 60.0, h) * smoothstep(0.965, 0.99, up) * (1.0 - real_map);
	if (farm_mask > 0.001) farm_mask *= smoothstep(0.38, 0.52, fbm(xz * 0.0021 + 7.0));
	if (farm_mask > 0.001) {
		float ang = (hash21(floor(xz / 900.0)) - 0.5) * 0.9;
		mat2 rot = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang)));
		vec2 fxz = rot * xz;
		vec2 fsize = vec2(118.0, 84.0);
		vec2 cell = floor(fxz / fsize);
		vec2 fuv = fract(fxz / fsize);
		float crop = hash21(cell * 1.37 + 4.1);
		vec3 fcol;
		if (crop < 0.28) fcol = vec3(0.62, 0.55, 0.26);       // ripe wheat
		else if (crop < 0.52) fcol = vec3(0.30, 0.44, 0.15);  // green crop
		else if (crop < 0.70) fcol = vec3(0.40, 0.30, 0.20);  // ploughed soil
		else if (crop < 0.85) fcol = vec3(0.45, 0.50, 0.22);  // hay meadow
		else fcol = vec3(0.24, 0.38, 0.14);                   // pasture
		float rows = 0.5 + 0.5 * sin((crop > 0.5 ? fuv.x : fuv.y) * 3.14159 * 34.0);
		fcol *= 0.90 + 0.14 * rows * step(crop, 0.85);
		fcol *= 0.92 + 0.16 * mid;
		float border = 1.0 - smoothstep(0.0, 0.025, min(min(fuv.x, 1.0 - fuv.x), min(fuv.y, 1.0 - fuv.y)));
		fcol = mix(fcol, vec3(0.17, 0.27, 0.10), border * 0.85);
		grass = mix(grass, fcol, farm_mask);
	}

	// Highland sage uplands
	float high_t = smoothstep(60.0, 180.0, h);
	vec3 col = mix(grass, highland_col * (0.86 + 0.24 * mid), high_t * 0.75);

	// Stratified rock on steep slopes and peaks
	float strata = sin(h * 0.65 + macro * 6.0) * 0.5 + 0.5;
	vec3 rock = mix(cliff_col_b, cliff_col_a, strata * 0.6 + mid * 0.4) * (0.9 + 0.2 * micro);
	float slope_rock = smoothstep(0.92, 0.72, up);
	float alt_rock = smoothstep(320.0, 520.0, h) * 0.70;
	float rock_mask = clamp(max(slope_rock, alt_rock), 0.0, 1.0);
	col = mix(col, rock, rock_mask);

	float snow_mask = smoothstep(520.0, 600.0, h + (macro - 0.5) * 40.0) * smoothstep(0.55, 0.80, up);
	// Seasonal snow blanket: thicker on high ground and flat surfaces, patchy in the lowlands
	float sn = season.z * smoothstep(0.45, 0.85, up) * smoothstep(0.15, 0.55, season.z * 0.9 + macro * 0.5 + (h - 30.0) / 300.0);
	snow_mask = max(snow_mask, clamp(sn, 0.0, 1.0) * (1.0 - wet_guard(h)));
	col = mix(col, snow_col, snow_mask);

	// Forested hills & mountainsides read as dark canopy from afar (matches tree placement noise)
	float grove = sin(xz.x * 0.0042) * cos(xz.y * 0.0045) + sin((xz.x + xz.y) * 0.008) * 0.5 + sin(xz.x * 0.019 + xz.y * 0.013) * 0.3;
	float forest = (h > 40.0 ? 1.0 : smoothstep(-0.25, 0.05, grove)) * smoothstep(0.6, 0.85, up) * (1.0 - snow_mask) * smoothstep(20.0, 34.0, h);
	forest *= smoothstep(1800.0, 4200.0, cam_d) * smoothstep(1400.0, 2400.0, dc);
	// real maps: wooded slopes from the foothills up (Korean hills are almost entirely forest)
	float mount = smoothstep(52.0, 75.0, h) * smoothstep(0.5, 0.8, up) * (1.0 - snow_mask);
	forest = mix(forest, max(forest, mount * mix(0.82, 1.0, smoothstep(300.0, 1500.0, cam_d))), real_map);
	vec3 fcol_s = forest_col;
	fcol_s = mix(fcol_s, vec3(0.42, 0.20, 0.07) + vec3(0.12, 0.08, 0.0) * mid, season.y * 0.75);
	fcol_s = mix(fcol_s, mix(vec3(0.20, 0.18, 0.15), snow_col * 0.85, season.z * 0.6), season.w * 0.6);
	col = mix(col, fcol_s * (0.8 + 0.4 * mid), forest * 0.75);

	// Tidal mudflats on the south-west coast (Yellow Sea style)
	float u = ((xz.y - city_center.y) - (xz.x - city_center.x)) * 0.7071;
	float flat_m = (1.0 - real_map) * smoothstep(5600.0, 6300.0, u) * smoothstep(19.0, 17.0, h) * smoothstep(water_level - 1.0, water_level + 0.2, h);
	col = mix(col, mudflat_col * (0.85 + 0.25 * mid) * (0.9 + 0.2 * sin(xz.x * 0.05 + xz.y * 0.03 + mid * 6.0)), flat_m);

	// Beaches & damp shoreline
	float sand_mask = 1.0 - smoothstep(water_level - 0.5, water_level + 3.2 + micro * 1.2, h);
	col = mix(col, sand_col * (0.90 + 0.18 * micro), sand_mask * 0.94);
	float wet_mask = 1.0 - smoothstep(water_level - 0.4, water_level + 1.0, h);
	col *= mix(1.0, 0.62, wet_mask);

	vec3 wn = v_world_norm;
	if (low_gfx < 0.5) {
		// Detail normals: grass tufts on flat ground, triplanar rock strata on cliffs
		float near_n = smoothstep(700.0, 40.0, cam_d);
		vec3 gn = texture(grass_normal, xz * 0.21).rgb * 2.0 - 1.0;
		vec3 gn2 = texture(grass_normal, xz * 0.047 + 0.37).rgb * 2.0 - 1.0;
		vec2 gslope = (gn.xy * 0.55 + gn2.xy * 0.45) * mix(0.25, 0.9, near_n);
		vec3 an = abs(v_world_norm);
		vec3 bw = an / (an.x + an.y + an.z);
		vec3 rx = texture(rock_normal, v_world_pos.zy * 0.06).rgb * 2.0 - 1.0;
		vec3 ry = texture(rock_normal, xz * 0.06).rgb * 2.0 - 1.0;
		vec3 rz = texture(rock_normal, v_world_pos.xy * 0.06).rgb * 2.0 - 1.0;
		vec3 rock_n = normalize(v_world_norm
			+ vec3(0.0, rx.y, rx.x) * bw.x * 1.4 + vec3(ry.x, 0.0, ry.y) * bw.y * 1.4 + vec3(rz.x, rz.y, 0.0) * bw.z * 1.4);
		vec3 grass_n = normalize(v_world_norm + vec3(gslope.x, 0.0, gslope.y));
		wn = normalize(mix(grass_n, rock_n, rock_mask));
		// Albedo micro-variation from the engine detail texture (breaks up tiling noise)
		float gd = texture(ground_detail, xz * 0.013).r;
		float gd2 = texture(ground_detail, xz * 0.11).r;
		col *= 0.86 + 0.22 * gd + 0.12 * (gd2 - 0.5) * near_n;
		// Cavity darkening in the grass normal valleys
		col *= 1.0 - (1.0 - gn.z) * 0.35 * near_n * (1.0 - rock_mask);

		// Drifting cumulus shadows
		vec2 cp = xz * 0.0016 + cloud_offset;
		float cm = smoothstep(0.52, 0.78, vnoise(cp) * 0.6 + vnoise(cp * 2.3) * 0.3 + vnoise(cp * 5.1) * 0.1);
		col *= 1.0 - cm * cloud_shadow;
	}

	// Info view: desaturate & lighten the world, then paint the heat map
	if (overlay_strength > 0.001) {
		float lum = dot(col, vec3(0.3, 0.59, 0.11));
		vec3 grey = vec3(0.58 + lum * 0.45);
		col = mix(col, grey, overlay_strength * 0.85);
		vec4 ov = texture(overlay_tex, xz / world_size);
		col = mix(col, ov.rgb, ov.a * overlay_strength);
	}

	if (map_mode > 0.001) {
		vec3 hyp = h < 60.0 ? mix(vec3(0.60, 0.74, 0.50), vec3(0.80, 0.82, 0.58), clamp((h - 16.0) / 44.0, 0.0, 1.0))
			: mix(vec3(0.80, 0.82, 0.58), vec3(0.62, 0.48, 0.36), clamp((h - 60.0) / 420.0, 0.0, 1.0));
		hyp = mix(hyp, vec3(0.96), smoothstep(480.0, 600.0, h));
		float c20 = abs(fract(h / 20.0 + 0.5) - 0.5) / max(fwidth(h / 20.0), 1e-4);
		float c100 = abs(fract(h / 100.0 + 0.5) - 0.5) / max(fwidth(h / 100.0), 1e-4);
		hyp *= 1.0 - (1.0 - clamp(c20, 0.0, 1.0)) * 0.22 - (1.0 - clamp(c100 * 0.5, 0.0, 1.0)) * 0.35;
		vec4 tl = texture(tiles_tex, xz / world_size);
		vec2 tf = fract(xz / tile_size);
		float tw = fwidth(xz.x / tile_size) * 1.5;
		float grid_line = 1.0 - smoothstep(0.0, tw, min(min(tf.x, 1.0 - tf.x), min(tf.y, 1.0 - tf.y)));
		vec3 mc = hyp;
		if (tl.r < 0.5) {
			mc = mix(mc, vec3(dot(mc, vec3(0.33))) * 0.72, 0.6);
			if (tl.g > 0.5) {
				mc = mix(mc, vec3(1.0, 0.85, 0.3), 0.28);
			}
		}
		mc = mix(mc, tl.r > 0.5 ? vec3(0.15, 0.55, 0.95) : (tl.g > 0.5 ? vec3(1.0, 0.8, 0.2) : vec3(0.35)), grid_line * 0.85);
		col = mix(col, mc, map_mode);
	}

	ALBEDO = col;
	ROUGHNESS = mix(0.90 - 0.10 * rock_mask, 0.28, wet_mask);
	METALLIC = 0.0;
	SPECULAR = mix(0.30, 0.6, wet_mask);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
