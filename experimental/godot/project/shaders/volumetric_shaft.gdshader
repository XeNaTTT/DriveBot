shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

// Additive volumetric light shaft with Fresnel edge fade, vertical falloff, and drifting wisps.
uniform vec4 beam_color : source_color = vec4(1.0, 0.78, 0.46, 0.18);
uniform float intensity : hint_range(0.0, 2.0) = 0.85;
uniform float edge_power : hint_range(0.5, 5.0) = 1.8;
uniform float drift_speed : hint_range(0.0, 1.0) = 0.12;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.12);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * noise2(p);
		p = p * 2.05 + vec2(5.2, 1.3);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(clamp(ndv, 0.0, 1.0), edge_power);
	float v_fade = smoothstep(0.0, 0.24, UV.y) * (1.0 - smoothstep(0.58, 1.0, UV.y));
	float h_fade = smoothstep(0.0, 0.22, UV.x) * (1.0 - smoothstep(0.78, 1.0, UV.x));
	float wisps = 0.65 + 0.55 * fbm2(vec2(UV.x * 4.5 + TIME * drift_speed * 0.45, UV.y * 2.2 - TIME * drift_speed));
	float alpha = beam_color.a * intensity * fresnel * v_fade * mix(0.45, 1.0, h_fade) * wisps;
	ALBEDO = beam_color.rgb * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
