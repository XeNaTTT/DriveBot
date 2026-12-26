shader_type canvas_item;

// Cinematic GTA 6 AR post-process overlay (runs on CanvasLayer 0, strictly below HUD layer 1).
// Applies edge chromatic aberration, teal-and-orange color grading with deep rich blacks,
// subtle cinema vignette, and animated 24fps organic 35mm film grain.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

uniform float effect_strength : hint_range(0.0, 1.0) = 1.0;
uniform float grade_strength : hint_range(0.0, 1.0) = 0.78;
uniform float ca_strength : hint_range(0.0, 0.01) = 0.0028;
uniform float grain_strength : hint_range(0.0, 0.12) = 0.038;
uniform float vignette_strength : hint_range(0.0, 0.8) = 0.28;

float film_hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 raw_col = texture(screen_texture, uv).rgb;
	if (effect_strength <= 0.001) {
		COLOR = vec4(raw_col, 1.0);
	} else {
		vec2 from_center = uv - vec2(0.5);
		float dist = length(from_center * vec2(1.0, 0.72)) * 2.0;

		// Sharp chromatic aberration focused at screen edges; clean center driving zone.
		float ca_mask = smoothstep(0.28, 1.05, dist);
		vec2 ca_dir = normalize(from_center + vec2(0.0001)) * ca_strength * ca_mask * effect_strength;
		vec3 col = vec3(
			texture(screen_texture, clamp(uv + ca_dir, vec2(0.001), vec2(0.999))).r,
			raw_col.g,
			texture(screen_texture, clamp(uv - ca_dir, vec2(0.001), vec2(0.999))).b
		);

		// GTA 6 cinematic grading: deep rich blacks, warm golden highlights, teal-and-orange split tone.
		float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
		vec3 toe_black = max(col - vec3(0.018), vec3(0.0)) * 1.045;
		vec3 shadow_teal = vec3(0.90, 1.02, 1.09);
		vec3 highlight_amber = vec3(1.10, 1.02, 0.90);
		vec3 split_tint = mix(shadow_teal, highlight_amber, smoothstep(0.18, 0.78, luma));
		vec3 graded = toe_black * split_tint;

		// Mild filmic S-curve and vibrant saturation boost.
		graded = mix(graded, graded * graded * (3.0 - 2.0 * graded), 0.22);
		float g_luma = dot(graded, vec3(0.2126, 0.7152, 0.0722));
		graded = mix(vec3(g_luma), graded, 1.14);
		col = mix(col, clamp(graded, 0.0, 1.0), grade_strength * effect_strength);

		// Organic 35mm film grain ticking at 24 fps, weighted strongest in mid-shadows.
		float frame_seed = floor(TIME * 24.0) * 0.173;
		float n1 = film_hash(uv * vec2(1280.0, 720.0) + vec2(frame_seed * 19.7, frame_seed * 43.1));
		float n2 = film_hash(uv * vec2(640.0, 360.0) - vec2(frame_seed * 11.3, frame_seed * 29.9));
		float grain = (n1 * 0.65 + n2 * 0.35 - 0.5) * 2.0;
		float grain_weight = smoothstep(0.0, 0.18, luma) * (1.0 - smoothstep(0.55, 1.0, luma) * 0.55);
		col += vec3(grain) * grain_strength * mix(0.45, 1.0, grain_weight) * effect_strength;

		// Subtle cinema lens vignette.
		float vig = 1.0 - smoothstep(0.52, 1.28, dist) * vignette_strength * effect_strength;
		col *= vig;

		COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
	}
}
