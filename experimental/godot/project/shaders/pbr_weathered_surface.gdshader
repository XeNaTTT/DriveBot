shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// High-frequency procedural PBR surface shader for Godot 4.6 Mobile/Metal AR.
// Styles:
//   0 = Automotive painted coachwork (panel seams, orange peel, micro-scratches, chipped steel edges, oil smudges)
//   1 = Bolted steel walls & structural trusses (plate seams, raised rivets/bolts, brushed grain, grime streaks)
//   2 = Grated industrial metal floor deck (slotted diamond/grid grating, dust/oil in recesses, scuffed raised ribs)
//   3 = Quilted padding & stitched leather (diamond-tufted cushions, organic leather grain, high-frequency stitching)
//   4 = Braided industrial cables & heavy rubber tread (helical weave relief, micro-grain, dust crevices)
//   5 = Weathered architectural concrete / Art-Deco stucco (pitted masonry, vertical grime streaks, chipped edges)

uniform int material_style : hint_range(0, 5) = 0;

uniform vec4 base_color : source_color = vec4(0.14, 0.72, 0.74, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.08, 0.11, 0.14, 1.0);
uniform vec4 bare_metal_color : source_color = vec4(0.70, 0.72, 0.75, 1.0);
uniform vec4 grime_color : source_color = vec4(0.16, 0.11, 0.08, 1.0);
uniform vec4 dust_color : source_color = vec4(0.50, 0.42, 0.34, 1.0);
uniform vec4 emissive_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);

uniform vec2 uv_scale = vec2(2.0, 2.0);
uniform float world_scale : hint_range(1.0, 200.0) = 42.0;
uniform float base_metallic : hint_range(0.0, 1.0) = 0.25;
uniform float base_roughness : hint_range(0.04, 1.0) = 0.34;
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float normal_strength : hint_range(0.0, 8.0) = 2.6;
uniform float scratch_intensity : hint_range(0.0, 1.0) = 0.45;
uniform float grime_intensity : hint_range(0.0, 1.0) = 0.48;
uniform float oil_smudge_intensity : hint_range(0.0, 1.0) = 0.32;
uniform float chip_intensity : hint_range(0.0, 1.0) = 0.38;
uniform float dust_intensity : hint_range(0.0, 1.0) = 0.40;
uniform float emissive_energy : hint_range(0.0, 10.0) = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(p);
		p = rot * p * 2.07 + vec2(13.1, 7.7);
		amp *= 0.5;
	}
	return v;
}

float scratch_layer(vec2 p) {
	// Layered anisotropic micro-scratches at two opposing angles.
	vec2 p1 = vec2(p.x * 1.4 + p.y * 0.25, p.y * 18.0);
	float s1 = smoothstep(0.86, 0.99, value_noise(p1)) * smoothstep(0.25, 0.78, value_noise(p * 2.3 + vec2(3.1, 8.4)));
	vec2 p2 = vec2(p.x * 0.35 - p.y * 1.35, p.x * 14.0 + p.y * 6.0);
	float s2 = smoothstep(0.88, 0.995, value_noise(p2)) * smoothstep(0.32, 0.82, value_noise(p * 3.1 + vec2(11.0, 2.5)));
	return clamp(s1 + s2 * 0.75, 0.0, 1.0);
}

float surface_height(vec2 p, vec2 wp, int style, out float crevice_ao, out float edge_mask, out float rib_mask) {
	crevice_ao = 1.0;
	edge_mask = 0.0;
	rib_mask = 0.0;

	if (style == 0) {
		// Automotive coachwork: panel seams + subtle orange-peel micro-bump + micro-scratches.
		vec2 cell = fract(p * 0.5);
		float d_edge = min(min(cell.x, 1.0 - cell.x), min(cell.y, 1.0 - cell.y));
		float seam = 1.0 - smoothstep(0.010, 0.026, d_edge);
		edge_mask = 1.0 - smoothstep(0.018, 0.095, d_edge);
		float orange_peel = value_noise(p * 19.0 + wp * 0.8) * 0.08 + value_noise(p * 37.0) * 0.04;
		float sc = scratch_layer(p * 1.8) * scratch_intensity;
		crevice_ao = 1.0 - seam * 0.72;
		rib_mask = edge_mask;
		return 0.72 + orange_peel - seam * 0.45 - sc * 0.16;
	} else if (style == 1) {
		// Bolted steel wall plates: seams + raised circular rivets/bolts + brushed metal grain.
		vec2 cell = fract(p * 0.75);
		float d_edge = min(min(cell.x, 1.0 - cell.x), min(cell.y, 1.0 - cell.y));
		float seam = 1.0 - smoothstep(0.012, 0.030, d_edge);
		edge_mask = 1.0 - smoothstep(0.022, 0.105, d_edge);
		vec2 b_uv = abs(cell - vec2(0.5)) - vec2(0.39, 0.39);
		float bolt_d = length(max(b_uv, vec2(0.0))) + length(vec2(min(max(cell.x, 1.0 - cell.x), 0.12) - 0.065, 0.0));
		float corner_bolt = 1.0 - smoothstep(0.026, 0.044, length(abs(cell - vec2(0.5)) - vec2(0.415, 0.415)));
		float mid_bolt_x = 1.0 - smoothstep(0.022, 0.038, length(vec2(abs(cell.x - 0.5) - 0.415, cell.y - 0.5)));
		float mid_bolt_y = 1.0 - smoothstep(0.022, 0.038, length(vec2(cell.x - 0.5, abs(cell.y - 0.5) - 0.415)));
		float bolts = max(corner_bolt, max(mid_bolt_x, mid_bolt_y));
		float brushed = value_noise(vec2(p.x * 26.0, p.y * 3.0)) * 0.09 + fbm3(p * 4.5) * 0.07;
		crevice_ao = clamp(1.0 - seam * 0.80 - (bolt_d * 0.0) + bolts * 0.15, 0.18, 1.0);
		rib_mask = clamp(bolts + edge_mask * 0.55, 0.0, 1.0);
		return 0.56 + brushed + bolts * 0.38 - seam * 0.42;
	} else if (style == 2) {
		// Grated industrial metal floor deck: diamond + grid grating ribs over deep dust recesses.
		vec2 gp = fract(p * 3.0);
		float gx = smoothstep(0.11, 0.19, abs(gp.x - 0.5));
		float gy = smoothstep(0.11, 0.19, abs(gp.y - 0.5));
		float frame_bar = 1.0 - gx * gy;
		vec2 dp = fract(vec2(p.x + p.y, p.x - p.y) * 4.2);
		float diag_rib = 1.0 - smoothstep(0.08, 0.17, abs(dp.x - 0.5)) * smoothstep(0.08, 0.17, abs(dp.y - 0.5));
		float rib = clamp(max(frame_bar, diag_rib * 0.88), 0.0, 1.0);
		float wear = value_noise(p * 18.0) * 0.10;
		crevice_ao = mix(0.22, 1.0, rib);
		rib_mask = rib;
		edge_mask = rib;
		return mix(0.08, 0.86 + wear, rib);
	} else if (style == 3) {
		// Quilted padding & stitched leather: diamond-tufted pillows + organic grain + stitch grooves.
		vec2 q = vec2(p.x + p.y, p.x - p.y) * 1.45;
		vec2 qf = fract(q) - vec2(0.5);
		float tuft = clamp(1.0 - (abs(qf.x) * 2.0) * (abs(qf.x) * 2.0), 0.0, 1.0)
			* clamp(1.0 - (abs(qf.y) * 2.0) * (abs(qf.y) * 2.0), 0.0, 1.0);
		float pillow = pow(tuft, 0.58);
		float seam_d = min(0.5 - abs(qf.x), 0.5 - abs(qf.y));
		float seam = 1.0 - smoothstep(0.015, 0.055, seam_d);
		float stitch_dash = step(0.45, fract((abs(qf.x) > abs(qf.y) ? q.y : q.x) * 14.0));
		float stitch = (1.0 - smoothstep(0.022, 0.042, seam_d)) * stitch_dash;
		float leather_grain = value_noise(p * 34.0 + fbm3(p * 9.0) * 1.4) * 0.11;
		crevice_ao = clamp(1.0 - seam * 0.68 - stitch * 0.25, 0.26, 1.0);
		edge_mask = seam;
		rib_mask = pillow;
		return 0.22 + pillow * 0.68 + leather_grain - stitch * 0.12;
	} else if (style == 4) {
		// Braided cables & heavy rubber tread: multi-strand helical weave + fine micro-grain.
		float u_w = p.x * 5.0;
		float v_w = p.y * 5.0;
		float strand_a = sin(u_w + v_w) * 0.5 + 0.5;
		float strand_b = sin(u_w - v_w + 1.5708) * 0.5 + 0.5;
		float weave = max(smoothstep(0.15, 0.92, strand_a), smoothstep(0.15, 0.92, strand_b));
		float overlap = abs(strand_a - strand_b);
		float grain = value_noise(p * 28.0) * 0.09;
		crevice_ao = clamp(0.32 + weave * 0.68, 0.28, 1.0);
		rib_mask = weave;
		edge_mask = 1.0 - smoothstep(0.05, 0.28, overlap);
		return 0.14 + weave * 0.66 + grain;
	} else {
		// Weathered architectural concrete / Art-Deco stucco: pitted pores + formwork seams + chips.
		vec2 cell = fract(p * 0.55);
		float d_edge = min(min(cell.x, 1.0 - cell.x), min(cell.y, 1.0 - cell.y));
		float seam = 1.0 - smoothstep(0.010, 0.025, d_edge);
		edge_mask = 1.0 - smoothstep(0.02, 0.11, d_edge);
		float pores = smoothstep(0.24, 0.78, value_noise(p * 22.0)) * 0.18;
		float body = fbm3(p * 3.8 + wp * 0.5) * 0.34;
		crevice_ao = clamp(1.0 - seam * 0.65 - (1.0 - pores / 0.18) * 0.14, 0.30, 1.0);
		rib_mask = edge_mask;
		return 0.38 + body + pores - seam * 0.32;
	}
}

void fragment() {
	vec2 surf_uv = UV * uv_scale;
	// Stable world-space projection for dust, grime streaks, and surface scale consistency.
	vec3 an = abs(v_world_normal);
	vec2 wp = (an.y > an.x && an.y > an.z) ? v_world_pos.xz :
		((an.x > an.z) ? v_world_pos.zy : v_world_pos.xy);
	wp *= world_scale;

	float eps = 0.012;
	float crevice_ao = 1.0;
	float edge_mask = 0.0;
	float rib_mask = 0.0;
	float dummy_ao = 1.0;
	float dummy_edge = 0.0;
	float dummy_rib = 0.0;

	vec2 p = mix(surf_uv, wp * 0.18, 0.35);
	float h = surface_height(p, wp, material_style, crevice_ao, edge_mask, rib_mask);
	float hx = surface_height(p + vec2(eps, 0.0), wp + vec2(eps, 0.0), material_style, dummy_ao, dummy_edge, dummy_rib);
	float hy = surface_height(p + vec2(0.0, eps), wp + vec2(0.0, eps), material_style, dummy_ao, dummy_edge, dummy_rib);

	vec3 n_map = normalize(vec3((h - hx) * normal_strength * 4.5, (h - hy) * normal_strength * 4.5, 1.0));
	NORMAL_MAP = n_map * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// Weathering masks: micro-scratches, chipped paint edges, sun-baked grime, oil smudges, corner dust.
	float scratches = scratch_layer(p * 2.1 + wp * 0.12) * scratch_intensity;
	float macro_noise = fbm3(wp * 0.22 + vec2(4.2, 9.7));
	float micro_noise = fbm3(wp * 1.15 + vec2(17.3, 2.9));

	float vertical_streak = fbm3(vec2(wp.x * 0.65, wp.y * 0.16));
	float grime_raw = mix(macro_noise, vertical_streak, 0.45);
	float grime = clamp(smoothstep(0.40, 0.80, grime_raw) * grime_intensity, 0.0, 1.0);

	float oil = clamp(smoothstep(0.64, 0.88, fbm3(wp * 0.38 + vec2(21.4, 5.1))) * oil_smudge_intensity, 0.0, 1.0);
	float chip_noise = smoothstep(0.48, 0.72, micro_noise);
	float chip = clamp((edge_mask * chip_noise + scratches * 0.45) * chip_intensity, 0.0, 1.0);

	// Fine dust accumulates in lower crevices, grates, and upward-facing recesses.
	float up_bias = clamp(v_world_normal.y * 0.5 + 0.5, 0.0, 1.0);
	float recess = clamp(1.0 - crevice_ao, 0.0, 1.0);
	float dust = clamp((recess * 1.25 + up_bias * smoothstep(0.42, 0.84, macro_noise) * 0.65) * dust_intensity, 0.0, 1.0);

	// Compose PBR channels.
	vec3 col = mix(base_color.rgb, secondary_color.rgb, clamp(0.18 * (1.0 - rib_mask), 0.0, 0.45));
	if (material_style == 2) {
		col = mix(secondary_color.rgb * 0.45, bare_metal_color.rgb * 0.72, rib_mask);
	} else if (material_style == 1) {
		col = mix(base_color.rgb, bare_metal_color.rgb * 0.85, rib_mask * 0.35);
	}

	// Micro-scratches expose lighter primer/steel sheen.
	col = mix(col, bare_metal_color.rgb * 0.92, clamp(scratches * 0.58, 0.0, 0.75));
	// Chipped paint edges expose bare brushed metal.
	col = mix(col, bare_metal_color.rgb, chip * (material_style == 0 || material_style == 1 ? 0.92 : 0.35));
	// Sun-baked grime & dark oil smudges.
	col = mix(col, grime_color.rgb, grime * 0.56);
	col = mix(col, vec3(0.05, 0.045, 0.04), oil * 0.62);
	// Warm dust accumulation in corners and floor grates.
	col = mix(col, dust_color.rgb, dust * 0.64);

	float metal = base_metallic;
	metal = mix(metal, 0.92, chip * (material_style == 0 || material_style == 1 ? 0.85 : 0.25));
	metal = mix(metal, 0.88, clamp(scratches * 0.42, 0.0, 0.6));
	metal = mix(metal, 0.08, dust * 0.85);
	metal = mix(metal, 0.14, grime * 0.55);

	float rough = base_roughness + (micro_noise - 0.5) * 0.14;
	rough = mix(rough, 0.26, scratches * 0.50);
	rough = mix(rough, 0.78, grime * 0.62);
	rough = mix(rough, 0.11, oil * 0.88);
	rough = mix(rough, 0.94, dust * 0.90);
	if (material_style == 2) {
		rough = mix(0.90, 0.24 + micro_noise * 0.14, rib_mask);
		rough = mix(rough, 0.10, oil * 0.85);
	}

	ALBEDO = col * mix(0.68, 1.0, crevice_ao);
	METALLIC = clamp(metal, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	SPECULAR = mix(0.45, 0.78, clamp(oil + (material_style == 0 ? 0.25 : 0.0), 0.0, 1.0));
	AO = clamp(crevice_ao * (1.0 - dust * 0.22), 0.15, 1.0);
	CLEARCOAT = clearcoat_amount * (1.0 - chip * 0.9) * (1.0 - dust * 0.85) * (1.0 - grime * 0.55);
	CLEARCOAT_ROUGHNESS = clamp(0.10 + grime * 0.35 + scratches * 0.25, 0.06, 0.85);
	EMISSION = emissive_color.rgb * emissive_energy;
}
